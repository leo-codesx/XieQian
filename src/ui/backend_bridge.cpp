#include "backend_bridge.h"

#include <algorithm>
#include <chrono>
#include <cmath>
#include <cstdint>
#include <random>
#include <string>
#include <utility>

#include <QCoreApplication>
#include <QDateTime>
#include <QDebug>
#include <QDir>
#include <QElapsedTimer>
#include <QEventLoop>
#include <QFile>
#include <QFileDialog>
#include <QFileInfo>
#include <QFutureWatcher>
#include <QHash>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QJsonValue>
#include <QSaveFile>
#include <QSettings>
#include <QSqlError>
#include <QSqlQuery>
#include <QStandardPaths>
#include <QTemporaryFile>
#include <QTimer>
#include <QVariantMap>

#include <QtConcurrent/QtConcurrentRun>

#include "text_decoder.h"
#include "xieqian/core/io/file_parser.h"

namespace {

constexpr int kMinDrawCount = 1;
constexpr int kMaxDrawCount = 10;
// 与开发者页输入框的上下限一致
constexpr double kMinWeight = 0.1;
constexpr double kMaxWeight = 1000.0;
// 成绩单调权时，没出现在成绩单上的人统一落到最低档
constexpr double kLowestScoreWeight = 0.5;
constexpr int kSaveDebounceMs = 220;
constexpr int kSchemaVersion = 2;
constexpr auto kConnectionName = "xieqian_state";

// Config 表的键名
constexpr auto kCfgAiKey = "ai_api_key";
constexpr auto kCfgAiBaseUrl = "ai_base_url";
constexpr auto kCfgAiModel = "ai_model";
constexpr auto kCfgSound = "sound_enabled";
constexpr auto kCfgMotion = "motion_enabled";
constexpr auto kCfgDynamic = "dynamic_weights";
constexpr auto kCfgDrawCount = "draw_count";
constexpr auto kCfgDrawStrategy = "draw_strategy";
constexpr auto kCfgActiveWheel = "active_wheel";
constexpr auto kCfgLastWheel = "last_selected_wheel";
constexpr auto kCfgCustomWheels = "custom_wheels";
constexpr auto kCfgFirstRunSeen = "first_run_seen";

std::mt19937_64 seededGenerator()
{
    std::random_device device;
    // 时间戳与对象地址一起进 seed_seq：部分平台的 random_device 会退化为确定性
    // 序列，单靠它无法保证每次启动的抽奖顺序不同。
    const std::uint64_t ticks = static_cast<std::uint64_t>(
        std::chrono::high_resolution_clock::now().time_since_epoch().count());
    const std::uint64_t wall = static_cast<std::uint64_t>(QDateTime::currentMSecsSinceEpoch());
    std::seed_seq seed{static_cast<std::uint32_t>(device()),
                       static_cast<std::uint32_t>(device()),
                       static_cast<std::uint32_t>(ticks),
                       static_cast<std::uint32_t>(ticks >> 32),
                       static_cast<std::uint32_t>(wall),
                       static_cast<std::uint32_t>(wall >> 32),
                       static_cast<std::uint32_t>(reinterpret_cast<std::uintptr_t>(&device)),
                       static_cast<std::uint32_t>(device())};
    return std::mt19937_64(seed);
}

bool hasStateArrays(const QJsonObject &root)
{
    return root.value(QStringLiteral("roster")).isArray() &&
           root.value(QStringLiteral("history")).isArray();
}

QString boolText(bool value)
{
    return value ? QStringLiteral("1") : QStringLiteral("0");
}

QString configText(const QHash<QString, QString> &config, const char *key, const QString &fallback)
{
    const QString value = config.value(QString::fromLatin1(key));
    return value.isEmpty() ? fallback : value;
}

bool configFlag(const QHash<QString, QString> &config, const char *key, bool fallback)
{
    const QString value = config.value(QString::fromLatin1(key));
    if (value.isEmpty()) {
        return fallback;
    }
    return value == QStringLiteral("1") || value == QStringLiteral("true");
}

bool looksLikeSqliteDatabase(const QString &path)
{
    QFile file(path);
    if (!file.open(QIODevice::ReadOnly)) {
        return false;
    }
    return file.read(16).startsWith("SQLite format 3");
}

// 判断目录是否落在系统盘（通常是 C:）。机房还原卡一般只还原系统盘，
// 数据放在这里等于每次重启都有被清空的风险。
bool isSystemDrivePath(const QString &path)
{
    if (path.isEmpty()) {
        return true;
    }

    const QString systemDrive =
        qEnvironmentVariable("SystemDrive", QStringLiteral("C:")).toUpper();
    const QString native = QDir::toNativeSeparators(QFileInfo(path).absoluteFilePath());
    return native.startsWith(systemDrive + QLatin1Char('\\'), Qt::CaseInsensitive);
}

void removeSqliteSidecars(const QString &dbPath)
{
    QFile::remove(dbPath + QStringLiteral("-wal"));
    QFile::remove(dbPath + QStringLiteral("-shm"));
    QFile::remove(dbPath + QStringLiteral("-journal"));
}

}  // namespace

BackendBridge::BackendBridge(QObject *parent)
    : QObject(parent),
      roster_(std::make_shared<xieqian::core::Roster>()),
      drawEngine_(std::make_unique<xieqian::core::DrawEngine>(seededGenerator())),
      aiManager_(std::make_unique<AiManager>())
{
    // 数据目录回退链：自定义目录 → AppData → Home → Temp，全部失败才退化到内存模式
    if (ensureWritableDataDirectory()) {
        if (openDatabase()) {
            beginHealthCheck();
        } else {
            (void)recoverFromCorruption(storageError_);
        }
    } else {
        storageReady_ = false;
        raiseStorageError(QStringLiteral("没有可写的数据目录，本次运行的数据只保存在内存中"));
        qWarning().noquote() << "[DB] memory-only | reason=no_writable_directory";
        emit storageReadyChanged();
    }

    aiManager_->setApiConfig(aiApiKey_, aiBaseUrl_, aiModel_);
    // 动态权重由 BackendBridge 在抽奖前用冻结快照计算，DrawEngine 保持纯加权采样，避免二次衰减。

    saveTimer_ = new QTimer(this);
    saveTimer_->setSingleShot(true);
    saveTimer_->setInterval(kSaveDebounceMs);
    connect(saveTimer_, &QTimer::timeout, this, [this]() { (void)writeState(); });

    if (QCoreApplication *app = QCoreApplication::instance()) {
        connect(app, &QCoreApplication::aboutToQuit, this, &BackendBridge::flushState);
    }
}

BackendBridge::~BackendBridge()
{
    flushState();
    closeDatabase();
}

// ─────────────────────────────────────────────────────────────
// SQLite 持久层
// ─────────────────────────────────────────────────────────────

bool BackendBridge::openDatabase()
{
    const QString path = dataFilePath();
    if (path.isEmpty()) {
        storageReady_ = false;
        raiseStorageError(QStringLiteral("没有可写的数据目录"));
        emit storageReadyChanged();
        return false;
    }

    QDir().mkpath(QFileInfo(path).absolutePath());

    // openDatabase 允许被反复调用（恢复损坏库、导入覆盖、启动重建都会走这里）。
    // 旧连接必须先在本对象里 close + 丢弃句柄副本，再 removeDatabase；否则同名
    // addDatabase 会顶替旧连接并触发 Qt 的 "connection still in use"，旧文件句柄也释放不掉。
    closeDatabase();

    const QString connection = QString::fromLatin1(kConnectionName);
    if (QSqlDatabase::contains(connection)) {
        // 兜底：本对象已无副本、注册表里仍残留（例如上次 open 失败后未清理）
        QSqlDatabase::removeDatabase(connection);
    }

    database_ = QSqlDatabase::addDatabase(QStringLiteral("QSQLITE"), connection);
    database_.setDatabaseName(path);
    database_.setConnectOptions(QStringLiteral("QSQLITE_BUSY_TIMEOUT=5000"));

    if (!database_.open()) {
        storageReady_ = false;
        raiseStorageError(QStringLiteral("无法打开数据库 %1：%2").arg(path, database_.lastError().text()));
        emit storageReadyChanged();
        return false;
    }

    QSqlQuery pragma(database_);
    pragma.exec(QStringLiteral("PRAGMA journal_mode=WAL"));
    pragma.exec(QStringLiteral("PRAGMA synchronous=FULL"));
    pragma.exec(QStringLiteral("PRAGMA foreign_keys=ON"));
    pragma.exec(QStringLiteral("PRAGMA busy_timeout=5000"));

    // 建表与迁移推迟到健康检查之后：损坏库上禁止先改结构
    storageReady_ = true;
    storageError_.clear();
    emit storageReadyChanged();
    return true;
}

void BackendBridge::closeDatabase()
{
    // QSqlDatabase 只是连接句柄的副本：Qt 要求按 close() → 丢弃本对象副本 →
    // removeDatabase() 的顺序清理。顺序反了会报 "connection still in use"，
    // 旧连接连同 data.db 的文件句柄都不会释放（Windows 上会让改名/覆盖直接失败）。
    QString connection;
    if (database_.isValid()) {
        connection = database_.connectionName();
        if (database_.isOpen()) {
            database_.close();
        }
        database_ = QSqlDatabase();
    }

    if (connection.isEmpty()) {
        // 本对象没有有效句柄时也清一次固定连接名，兜住 open 失败/重复打开遗留的注册项
        connection = QString::fromLatin1(kConnectionName);
    }
    if (QSqlDatabase::contains(connection)) {
        QSqlDatabase::removeDatabase(connection);
    }
}

bool BackendBridge::ensureSchema()
{
    QSqlQuery query(database_);
    int version = 0;
    if (query.exec(QStringLiteral("PRAGMA user_version")) && query.next()) {
        version = query.value(0).toInt();
    }

    // 比当前程序更新的库不降级，避免新字段被旧程序误读
    if (version > kSchemaVersion) {
        raiseStorageError(QStringLiteral("数据库版本（%1）高于当前程序（%2），请升级程序后再打开")
                              .arg(version)
                              .arg(kSchemaVersion));
        return false;
    }
    if (version == kSchemaVersion) {
        return true;
    }

    if (!database_.transaction()) {
        raiseStorageError(QStringLiteral("开启迁移事务失败：%1").arg(database_.lastError().text()));
        return false;
    }

    bool ok = true;
    QString failure;

    if (version < 1) {
        const QStringList statements{
            QStringLiteral("CREATE TABLE IF NOT EXISTS roster ("
                           "id INTEGER PRIMARY KEY AUTOINCREMENT,"
                           "name TEXT NOT NULL,"
                           "student_id TEXT NOT NULL DEFAULT '',"
                           "group_name TEXT NOT NULL DEFAULT '',"
                           "enabled INTEGER NOT NULL DEFAULT 1,"
                           "weight REAL NOT NULL DEFAULT 1.0,"
                           "draw_count INTEGER NOT NULL DEFAULT 0,"
                           "streak INTEGER NOT NULL DEFAULT 0,"
                           "position INTEGER NOT NULL DEFAULT 0)"),
            QStringLiteral("CREATE TABLE IF NOT EXISTS history ("
                           "id INTEGER PRIMARY KEY AUTOINCREMENT,"
                           "name TEXT NOT NULL,"
                           "created_at TEXT NOT NULL)"),
            QStringLiteral("CREATE TABLE IF NOT EXISTS config ("
                           "\"key\" TEXT PRIMARY KEY,"
                           "\"value\" TEXT NOT NULL)"),
            QStringLiteral("CREATE INDEX IF NOT EXISTS idx_roster_position ON roster(position)"),
            QStringLiteral("CREATE INDEX IF NOT EXISTS idx_history_id ON history(id)"),
        };
        for (const QString &statement : statements) {
            if (!query.exec(statement)) {
                ok = false;
                failure = query.lastError().text();
                break;
            }
        }
    }

    // v2：JSON → SQLite 后的第一版，结构无新增（索引已在 v1 建立）

    if (ok) {
        if (!query.exec(QStringLiteral("PRAGMA user_version = %1").arg(kSchemaVersion))) {
            ok = false;
            failure = query.lastError().text();
        }
    }

    if (!ok) {
        database_.rollback();
        raiseStorageError(QStringLiteral("数据库迁移失败，已回滚：%1").arg(failure));
        return false;
    }

    if (!database_.commit()) {
        const QString message = database_.lastError().text();
        database_.rollback();
        raiseStorageError(QStringLiteral("迁移提交失败，已回滚：%1").arg(message));
        return false;
    }

    return true;
}

void BackendBridge::beginHealthCheck()
{
    const QString path = dataFilePath();
    if (path.isEmpty()) {
        return;
    }

    healthWatcher_ = new QFutureWatcher<xieqian::storage::Health>(this);
    healthWatcher_->setFuture(
        QtConcurrent::run([path]() { return xieqian::storage::quickCheck(path); }));

    // 主线程最多等 200ms；期间让事件循环继续跑，避免 UI 冻结
    QEventLoop loop;
    QTimer probe;
    probe.setSingleShot(true);
    connect(&probe, &QTimer::timeout, &loop, &QEventLoop::quit);
    connect(healthWatcher_, &QFutureWatcher<xieqian::storage::Health>::finished, &loop,
            &QEventLoop::quit);
    probe.start(200);
    loop.exec();

    if (healthWatcher_->isFinished()) {
        finishHealthCheck(healthWatcher_->result());
        delete healthWatcher_;
        healthWatcher_ = nullptr;
        return;
    }

    // 超时：先乐观放行，结果回来后补处理。finished 由 QFutureWatcher 在其所属
    // 线程（主线程）派发，因此这里的状态修改与信号发射都在主线程；处理完立刻
    // 把 watcher 交给 deleteLater 并清空成员，避免留下悬挂指针。
    connect(healthWatcher_, &QFutureWatcher<xieqian::storage::Health>::finished, this, [this]() {
        QFutureWatcher<xieqian::storage::Health> *watcher = healthWatcher_;
        healthWatcher_ = nullptr;
        if (watcher == nullptr) {
            return;
        }
        finishHealthCheck(watcher->result());
        watcher->deleteLater();
    });
    if (healthWatcher_ != nullptr && healthWatcher_->isFinished()) {
        QFutureWatcher<xieqian::storage::Health> *watcher = healthWatcher_;
        healthWatcher_ = nullptr;
        finishHealthCheck(watcher->result());
        delete watcher;
        return;
    }

    storageReady_ = true;
    emit storageReadyChanged();
}

void BackendBridge::finishHealthCheck(const xieqian::storage::Health &health)
{
    if (healthHandled_) {
        return;
    }
    healthHandled_ = true;

    if (!health.ok) {
        (void)recoverFromCorruption(health.detail);
        return;
    }

    if (!ensureSchema()) {
        // 迁移失败时保留原库，不重建、不覆盖
        storageReady_ = false;
        emit storageReadyChanged();
        return;
    }

    // 老版本把状态写在 data.json 里，首次升级时自动迁移进 SQLite
    if (migrateLegacyJson()) {
        (void)readState();
    }

    storageReady_ = true;
    emit storageReadyChanged();
    emit rosterUpdated();
    emit historyUpdated();
    emit customWheelsChanged();
    emit drawSettingsChanged();
    emit soundEnabledChanged();
    emit motionEnabledChanged();
    emit dynamicWeightsChanged();
    emit aiConfigChanged();
}

bool BackendBridge::recoverFromCorruption(const QString &reason)
{
    const QString path = dataFilePath();
    if (path.isEmpty()) {
        storageReady_ = false;
        emit storageReadyChanged();
        return false;
    }

    // 先把 WAL 合并回主库，再关闭连接，否则改名后 --wal 会残留
    if (database_.isValid() && database_.isOpen()) {
        QSqlQuery checkpoint(database_);
        checkpoint.exec(QStringLiteral("PRAGMA wal_checkpoint(TRUNCATE)"));
    }
    closeDatabase();

    // 除带时间戳的隔离文件外，再留一份固定名 data.db.bak：用户与售后看到 .bak
    // 就知道这里曾检测到损坏，也便于人工取证。复制失败不阻断重建流程。
    if (QFile::exists(path)) {
        const QString bakPath = path + QStringLiteral(".bak");
        QFile::remove(bakPath);
        if (!QFile::copy(path, bakPath)) {
            qWarning().noquote() << "[DB] bak copy skipped | path=" << bakPath;
        }
    }

    const QString stamp = QDateTime::currentDateTime().toString(QStringLiteral("yyyyMMdd_HHmmss"));
    const xieqian::storage::Isolation isolation = xieqian::storage::isolateCorrupted(path, stamp);
    if (!isolation.ok) {
        storageReady_ = false;
        raiseStorageError(QStringLiteral("数据库损坏且无法隔离（文件可能被占用）：%1")
                              .arg(isolation.failed.join(QStringLiteral("、"))));
        qWarning().noquote() << "[DB] recovery blocked | reason=rename_failed | files="
                             << isolation.failed.join(QStringLiteral(","));
        emit storageReadyChanged();
        return false;
    }

    if (!openDatabase() || !ensureSchema()) {
        storageReady_ = false;
        raiseStorageError(QStringLiteral("损坏数据库已隔离，但新建数据库失败：%1").arg(storageError_));
        emit storageReadyChanged();
        return false;
    }

    qWarning().noquote() << "[DB] recovered | oldFile=" << isolation.target << "| reason=" << reason;
    // 记录隔离结果，main.cpp 启动后据此弹窗告知“数据已隔离并重置”，避免用户以为数据无故消失
    recoveredDatabasePath_ = isolation.target;
    storageReady_ = true;
    emit storageReadyChanged();
    emit storageRecovered(isolation.target);
    emit rosterUpdated();
    emit historyUpdated();
    emit customWheelsChanged();
    emit drawSettingsChanged();
    emit aiConfigChanged();
    return true;
}

bool BackendBridge::ensureWritableDataDirectory()
{
    QStringList candidates;
    QSettings settings(QStringLiteral("HKEY_CURRENT_USER\\Software\\XieQian"), QSettings::NativeFormat);
    const QString custom = settings.value(QStringLiteral("DataPath")).toString().trimmed();
    if (!custom.isEmpty()) {
        candidates << custom;
    }
    candidates << QStandardPaths::writableLocation(QStandardPaths::AppDataLocation)
               << QStandardPaths::writableLocation(QStandardPaths::HomeLocation)
               << QStandardPaths::writableLocation(QStandardPaths::TempLocation);
    candidates.removeDuplicates();

    const auto samePath = [](const QString &left, const QString &right) {
        return QFileInfo(left).absoluteFilePath().compare(QFileInfo(right).absoluteFilePath(),
                                                          Qt::CaseInsensitive)
               == 0;
    };

    for (const QString &candidate : candidates) {
        if (candidate.isEmpty()) {
            continue;
        }
        if (!QDir().mkpath(candidate)) {
            qWarning().noquote() << "[DB] path rejected | dir=" << candidate << "| reason=mkpath_failed";
            continue;
        }

        // 用临时文件探写，避免只靠权限位误判（机房还原卡目录常见）
        QTemporaryFile probe(QDir(candidate).filePath(QStringLiteral("xq_probe_XXXXXX")));
        if (!probe.open()) {
            qWarning().noquote() << "[DB] path rejected | dir=" << candidate << "| reason=not_writable";
            continue;
        }
        probe.close();

        dataDirectory_ = candidate;
        const bool usedRegistryPath = !custom.isEmpty() && samePath(candidate, custom);
        // 两种风险都算“可能被还原清空”：注册表 DataPath 缺失走了回退链，
        // 或用户自己把目录选在了系统盘。界面会据此显示警示横幅。
        dataPathWarning_ = !usedRegistryPath || isSystemDrivePath(candidate);
        qInfo().noquote() << "[DB] data directory | path=" << dataDirectory_
                          << "| fromRegistry=" << usedRegistryPath
                          << "| systemDrive=" << isSystemDrivePath(candidate);
        emit databasePathChanged();
        return true;
    }

    dataPathWarning_ = true;
    return false;
}

QString BackendBridge::databasePath() const
{
    if (dataDirectory_.isEmpty()) {
        return QString();
    }
    return QDir(dataDirectory_).filePath(QStringLiteral("data.db"));
}

bool BackendBridge::dataPathWarning() const
{
    return dataPathWarning_;
}

QString BackendBridge::recoveredDatabasePath() const
{
    return recoveredDatabasePath_;
}

bool BackendBridge::readState()
{
    if (!storageReady_) {
        return false;
    }

    roster_->clear();
    invalidateRosterIndex();
    {
        QSqlQuery query(database_);
        query.prepare(QStringLiteral(
            "SELECT name, student_id, group_name, enabled, weight, draw_count, streak "
            "FROM roster ORDER BY position ASC, id ASC"));
        if (query.exec()) {
            while (query.next()) {
                xieqian::core::Participant participant;
                participant.name = query.value(0).toString().toStdString();
                participant.studentId = query.value(1).toString().toStdString();
                participant.group = query.value(2).toString().toStdString();
                participant.enabled = query.value(3).toInt() != 0;
                participant.weight = query.value(4).toDouble();
                participant.drawCount = query.value(5).toInt();
                participant.streak = query.value(6).toInt();
                if (!participant.name.empty()) {
                    roster_->add(std::move(participant));
                }
            }
        } else {
            raiseStorageError(QStringLiteral("读取名单失败：%1").arg(query.lastError().text()));
        }
    }

    history_.clear();
    pendingHistory_.clear();
    historyRewritePending_ = false;
    {
        QSqlQuery query(database_);
        query.prepare(QStringLiteral("SELECT name, created_at FROM history ORDER BY id ASC"));
        if (query.exec()) {
            while (query.next()) {
                HistoryEntry entry;
                entry.name = query.value(0).toString();
                entry.time = query.value(1).toString();
                if (!entry.name.isEmpty()) {
                    history_.push_back(entry);
                }
            }
        } else {
            raiseStorageError(QStringLiteral("读取历史失败：%1").arg(query.lastError().text()));
        }
    }

    QHash<QString, QString> config;
    {
        QSqlQuery query(database_);
        if (query.exec(QStringLiteral("SELECT \"key\", \"value\" FROM config"))) {
            while (query.next()) {
                config.insert(query.value(0).toString(), query.value(1).toString());
            }
        }
    }

    aiApiKey_ = configText(config, kCfgAiKey, QString());
    aiBaseUrl_ = configText(config, kCfgAiBaseUrl, QString());
    aiModel_ = configText(config, kCfgAiModel, QString());
    soundEnabled_ = configFlag(config, kCfgSound, true);
    motionEnabled_ = configFlag(config, kCfgMotion, true);
    dynamicWeights_ = configFlag(config, kCfgDynamic, false);
    firstRunSeen_ = configFlag(config, kCfgFirstRunSeen, false);
    drawCount_ = std::clamp(configText(config, kCfgDrawCount, QStringLiteral("1")).toInt(),
                            kMinDrawCount, kMaxDrawCount);
    drawStrategy_ = static_cast<xieqian::core::DrawStrategy>(
        std::clamp(configText(config, kCfgDrawStrategy, QStringLiteral("0")).toInt(), 0, 2));

    activeWheelName_ = configText(config, kCfgActiveWheel, QString());
    lastSelectedWheel_ = configText(config, kCfgLastWheel, QString());

    customWheels_.clear();
    const QJsonDocument wheelsDocument =
        QJsonDocument::fromJson(configText(config, kCfgCustomWheels, QStringLiteral("[]")).toUtf8());
    if (wheelsDocument.isArray()) {
        for (const QJsonValue &value : wheelsDocument.array()) {
            const QJsonObject entry = value.toObject();
            const QString name = entry.value(QStringLiteral("name")).toString().trimmed();
            if (name.isEmpty()) {
                continue;
            }

            QStringList options;
            for (const QJsonValue &option : entry.value(QStringLiteral("options")).toArray()) {
                const QString text = option.toString().trimmed();
                if (!text.isEmpty() && !options.contains(text)) {
                    options.append(text);
                }
            }
            if (options.size() >= 2) {
                customWheels_.push_back(CustomWheel{name, options});
            }
        }
    }

    const auto active = std::find_if(customWheels_.begin(), customWheels_.end(),
                                     [this](const CustomWheel &wheel) {
                                         return wheel.name == activeWheelName_;
                                     });
    if (active == customWheels_.end()) {
        activeWheelName_ = customWheels_.empty() ? QString() : customWheels_.back().name;
    }

    // 动态权重只对加权策略有意义，历史配置里若不一致则以策略为准
    if (drawStrategy_ != xieqian::core::DrawStrategy::Weighted) {
        dynamicWeights_ = false;
    }

    drawEngine_->clearDrawnHistory();
    aiManager_->setApiConfig(aiApiKey_, aiBaseUrl_, aiModel_);
    return true;
}

bool BackendBridge::writeState()
{
    if (!storageReady_ || !database_.isOpen()) {
        return false;
    }

    const bool rewriteHistory = historyRewritePending_;
    const QVector<HistoryEntry> pending = pendingHistory_;

    if (!database_.transaction()) {
        raiseStorageError(QStringLiteral("开启事务失败：%1").arg(database_.lastError().text()));
        emit storageWriteFailed(storageError_);
        return false;
    }

    bool ok = true;
    QString failure;

    {
        QSqlQuery query(database_);

        // 名单全量重写：人数少、顺序敏感，一次性覆盖最不容易产生半截状态
        if (ok && !query.exec(QStringLiteral("DELETE FROM roster"))) {
            ok = false;
            failure = query.lastError().text();
        }
        if (ok) {
            query.prepare(QStringLiteral(
                "INSERT INTO roster(name, student_id, group_name, enabled, weight, draw_count, streak, position) "
                "VALUES(?, ?, ?, ?, ?, ?, ?, ?)"));
            for (std::size_t index = 0; index < roster_->size(); ++index) {
                const xieqian::core::Participant &participant = roster_->at(index);
                query.bindValue(0, QString::fromStdString(participant.name));
                query.bindValue(1, QString::fromStdString(participant.studentId));
                query.bindValue(2, QString::fromStdString(participant.group));
                query.bindValue(3, participant.enabled ? 1 : 0);
                query.bindValue(4, participant.weight);
                query.bindValue(5, participant.drawCount);
                query.bindValue(6, participant.streak);
                query.bindValue(7, static_cast<int>(index));
                if (!query.exec()) {
                    ok = false;
                    failure = query.lastError().text();
                    break;
                }
            }
        }

        // 历史：导入/清空时全量重写，平时只追加未落盘的行
        if (ok && rewriteHistory) {
            if (!query.exec(QStringLiteral("DELETE FROM history"))) {
                ok = false;
                failure = query.lastError().text();
            } else {
                query.prepare(QStringLiteral("INSERT INTO history(name, created_at) VALUES(?, ?)"));
                for (const HistoryEntry &entry : history_) {
                    query.bindValue(0, entry.name);
                    query.bindValue(1, entry.time);
                    if (!query.exec()) {
                        ok = false;
                        failure = query.lastError().text();
                        break;
                    }
                }
            }
        } else if (ok && !pending.isEmpty()) {
            query.prepare(QStringLiteral("INSERT INTO history(name, created_at) VALUES(?, ?)"));
            for (const HistoryEntry &entry : pending) {
                query.bindValue(0, entry.name);
                query.bindValue(1, entry.time);
                if (!query.exec()) {
                    ok = false;
                    failure = query.lastError().text();
                    break;
                }
            }
        }

        // 配置全量重写：键值少，保证删除的转盘不会留下幽灵配置
        if (ok) {
            if (!query.exec(QStringLiteral("DELETE FROM config"))) {
                ok = false;
                failure = query.lastError().text();
            } else {
                query.prepare(QStringLiteral("INSERT INTO config(\"key\", \"value\") VALUES(?, ?)"));
                const auto put = [&query, &ok, &failure](const char *key, const QString &value) {
                    query.bindValue(0, QString::fromLatin1(key));
                    query.bindValue(1, value);
                    if (!query.exec()) {
                        ok = false;
                        failure = query.lastError().text();
                    }
                };

                QJsonArray wheelArray;
                for (const CustomWheel &wheel : customWheels_) {
                    QJsonObject entry;
                    entry.insert(QStringLiteral("name"), wheel.name);
                    entry.insert(QStringLiteral("options"), QJsonArray::fromStringList(wheel.options));
                    wheelArray.append(entry);
                }
                const QString wheelsJson =
                    QString::fromUtf8(QJsonDocument(wheelArray).toJson(QJsonDocument::Compact));

                put(kCfgAiKey, aiApiKey_);
                put(kCfgAiBaseUrl, aiBaseUrl_);
                put(kCfgAiModel, aiModel_);
                put(kCfgSound, boolText(soundEnabled_));
                put(kCfgMotion, boolText(motionEnabled_));
                put(kCfgDynamic, boolText(dynamicWeights_));
                put(kCfgDrawCount, QString::number(drawCount_));
                put(kCfgDrawStrategy, QString::number(static_cast<int>(drawStrategy_)));
                put(kCfgActiveWheel, activeWheelName_);
                put(kCfgLastWheel, lastSelectedWheel_);
                put(kCfgCustomWheels, wheelsJson);
                put(kCfgFirstRunSeen, boolText(firstRunSeen_));
            }
        }
    }

    if (!ok) {
        database_.rollback();
        raiseStorageError(QStringLiteral("保存数据失败：%1").arg(failure));
        emit storageWriteFailed(storageError_);
        return false;
    }

    if (!database_.commit()) {
        const QString message = database_.lastError().text();
        database_.rollback();
        raiseStorageError(QStringLiteral("提交事务失败：%1").arg(message));
        emit storageWriteFailed(storageError_);
        return false;
    }

    historyRewritePending_ = false;
    pendingHistory_.clear();
    dirty_ = false;
    return true;
}

bool BackendBridge::migrateLegacyJson()
{
    const QString legacyPath = legacyJsonPath();
    QFile legacyFile(legacyPath);
    if (!legacyFile.exists()) {
        return true;
    }

    qint64 existingRows = 0;
    {
        QSqlQuery query(database_);
        if (query.exec(QStringLiteral("SELECT COUNT(*) FROM roster")) && query.next()) {
            existingRows = query.value(0).toLongLong();
        }
    }
    if (existingRows > 0) {
        return true;
    }

    if (!legacyFile.open(QIODevice::ReadOnly)) {
        qWarning() << "cannot read legacy json:" << legacyPath;
        return false;
    }
    const QJsonDocument document = QJsonDocument::fromJson(legacyFile.readAll());
    legacyFile.close();

    if (!document.isObject() || !hasStateArrays(document.object())) {
        qWarning() << "legacy json is not a valid state file:" << legacyPath;
        return true;
    }

    applyData(document.object());
    if (!writeState()) {
        qWarning() << "legacy migration failed; keeping migrated data in memory only";
        return false;
    }

    const QString migratedPath = legacyPath + QStringLiteral(".migrated");
    QFile::remove(migratedPath);
    if (!QFile::rename(legacyPath, migratedPath)) {
        qWarning() << "cannot rename migrated json:" << legacyPath;
    }
    return true;
}

void BackendBridge::saveState()
{
    dirty_ = true;
    if (saveTimer_ != nullptr) {
        saveTimer_->start();
    } else {
        (void)writeState();
    }
}

void BackendBridge::flushState()
{
    if (saveTimer_ != nullptr) {
        saveTimer_->stop();
    }
    if (dirty_) {
        (void)writeState();
    }
}

void BackendBridge::raiseStorageError(const QString &message)
{
    storageError_ = message;
    qWarning().noquote() << message;
}

QString BackendBridge::dataFilePath()
{
    if (dataDirectory_.isEmpty()) {
        return QString();
    }
    return QDir(dataDirectory_).filePath(QStringLiteral("data.db"));
}

QString BackendBridge::legacyJsonPath()
{
    const QString path = dataFilePath();
    if (path.isEmpty()) {
        return QString();
    }
    return QFileInfo(path).absoluteDir().filePath(QStringLiteral("data.json"));
}

// ─────────────────────────────────────────────────────────────
// 抽签
// ─────────────────────────────────────────────────────────────

QString BackendBridge::drawWinner()
{
    std::vector<double> weights;
    const std::vector<xieqian::core::Participant> frozen = buildDrawSnapshot(weights);

    // 动态权重：把快照里已经算好的 effectiveWeight 显式交给引擎，引擎不再二次衰减；
    // 其它策略保持原有语义（等概率 / 防连抽），由引擎内部处理。
    const std::vector<xieqian::core::Participant> winners =
        dynamicWeights_ ? drawEngine_->drawWithWeights(frozen, 1, weights)
                        : drawEngine_->draw(frozen, 1, drawStrategy_);
    if (winners.empty()) {
        return QStringLiteral("无可用名单");
    }

    const QString name = QString::fromStdString(winners.front().name);
    recordDraw(winners);
    emit winnerDrawn(name);
    return name;
}

QVariantList BackendBridge::drawMultipleWinners()
{
    QVariantList winners;
    QStringList names;

    std::vector<double> weights;
    const std::vector<xieqian::core::Participant> frozen = buildDrawSnapshot(weights);
    const std::vector<xieqian::core::Participant> picked =
        dynamicWeights_ ? drawEngine_->drawWithWeights(frozen, drawCount_, weights)
                        : drawEngine_->draw(frozen, drawCount_, drawStrategy_);
    for (const xieqian::core::Participant &participant : picked) {
        const QString name = QString::fromStdString(participant.name);
        names.append(name);
        winners.append(name);
    }

    recordDraw(picked);
    if (!names.isEmpty()) {
        emit winnersDrawn(names);
    }
    return winners;
}

void BackendBridge::updateDrawSettings(int count, int strategy)
{
    if (strategy < static_cast<int>(xieqian::core::DrawStrategy::Random) ||
        strategy > static_cast<int>(xieqian::core::DrawStrategy::Weighted)) {
        return;
    }

    const int nextCount = std::clamp(count, kMinDrawCount, kMaxDrawCount);
    const auto nextStrategy = static_cast<xieqian::core::DrawStrategy>(strategy);

    bool changed = false;
    if (drawCount_ != nextCount) {
        drawCount_ = nextCount;
        changed = true;
    }
    if (drawStrategy_ != nextStrategy) {
        drawStrategy_ = nextStrategy;
        changed = true;
    }

    // 动态权重只对加权策略有意义：切到其它策略时同步关闭，避免开关与概率表里不一
    if (drawStrategy_ != xieqian::core::DrawStrategy::Weighted && dynamicWeights_) {
        dynamicWeights_ = false;
        emit dynamicWeightsChanged();
        changed = true;
    }

    if (!changed) {
        return;
    }

    saveState();
    emit drawSettingsChanged();
}

std::vector<xieqian::core::Participant> BackendBridge::buildDrawSnapshot(
    std::vector<double> &weights) const
{
    // 快照在开奖前一次性冻结：本次抽样的概率与转盘扇区都基于这份副本，
    // 中签后的 drawCount/streak 只写回原始名单，不会污染本次抽样。
    std::vector<xieqian::core::Participant> snapshot = roster_->enabledParticipants();
    weights.clear();
    if (!dynamicWeights_) {
        return snapshot;
    }

    weights.reserve(snapshot.size());
    std::vector<double> baseWeights;
    baseWeights.reserve(snapshot.size());
    for (xieqian::core::Participant &participant : snapshot) {
        baseWeights.push_back(participant.weight);
        // 唯一公式来源：core::dynamicWeight = base * exp(-drawCount/3) * max(0.1, 1-streak*0.2)
        const double effective = calculateEffectiveWeight(participant);
        participant.weight = effective;
        weights.push_back(effective);
    }
    logWeightSnapshot(snapshot, baseWeights);
    return snapshot;
}

double BackendBridge::calculateEffectiveWeight(const xieqian::core::Participant &participant) const
{
    if (!dynamicWeights_) {
        return participant.weight;
    }

    // 与 DrawEngine 及测试共用同一套动态权重公式，避免两边衰减系数不一致
    return xieqian::core::dynamicWeight(participant);
}

double BackendBridge::effectiveWeight(const xieqian::core::Participant &participant) const
{
    // 加权模式：扇区宽度 = 真实权重（动态模式下含衰减惩罚）
    if (drawStrategy_ == xieqian::core::DrawStrategy::Weighted) {
        return calculateEffectiveWeight(participant);
    }

    // 防连抽：已中签者本轮概率为 0，扇区收成 0 宽度；
    // 当所有人都抽过时引擎会退回全员随机，此时全 0 权重在 WheelItem 里同样回落为等分。
    if (drawStrategy_ == xieqian::core::DrawStrategy::NoRepeat) {
        return drawEngine_->isDrawn(participant) ? 0.0 : 1.0;
    }

    // 等概率：所有人都一样宽
    return 1.0;
}

void BackendBridge::rebuildRosterIndex() const
{
    rosterIndexById_.clear();
    rosterIndexById_.reserve(static_cast<int>(roster_->size()));
    for (std::size_t index = 0; index < roster_->size(); ++index) {
        const QString id =
            QString::fromStdString(xieqian::core::participantId(roster_->at(index)));
        // 与线性扫描一致：重复标识只认第一次出现
        if (!rosterIndexById_.contains(id)) {
            rosterIndexById_.insert(id, index);
        }
    }
    rosterIndexDirty_ = false;
}

void BackendBridge::invalidateRosterIndex() const
{
    rosterIndexDirty_ = true;
}

// 转盘刷新时 QML 会按人调用一次；基座是整个 enabled 名单，千人以上线性扫描会退化成 O(n²)
double BackendBridge::getEffectiveWeight(const QString &id) const
{
    if (id.isEmpty() || roster_->size() == 0) {
        return 0.0;
    }

    if (rosterIndexDirty_ || static_cast<std::size_t>(rosterIndexById_.size()) != roster_->size()) {
        rebuildRosterIndex();
    }

    const auto resolve = [this, &id]() -> const xieqian::core::Participant * {
        const auto it = rosterIndexById_.constFind(id);
        if (it == rosterIndexById_.constEnd() || it.value() >= roster_->size()) {
            return nullptr;
        }
        const xieqian::core::Participant &participant = roster_->at(it.value());
        // 索引过期（名单刚增删）时不能拿错人：校验失败直接当未命中
        if (QString::fromStdString(xieqian::core::participantId(participant)) != id) {
            return nullptr;
        }
        return &participant;
    };

    if (const auto *participant = resolve()) {
        return effectiveWeight(*participant);
    }

    // 索引与名单不一致：重建一次再查，避免返回 0 导致扇区突然消失
    rebuildRosterIndex();
    if (const auto *participant = resolve()) {
        return effectiveWeight(*participant);
    }
    return 0.0;
}

void BackendBridge::logWeightSnapshot(const std::vector<xieqian::core::Participant> &snapshot,
                                      const std::vector<double> &baseWeights) const
{
    double total = 0.0;
    for (const xieqian::core::Participant &participant : snapshot) {
        total += participant.weight;
    }

    qDebug().noquote() << QStringLiteral("[WEIGHT] snapshot | pool=%1 | total=%2 | dynamic=on")
                              .arg(snapshot.size())
                              .arg(QString::number(total, 'f', 6));

    constexpr std::size_t kPreview = 8;
    const std::size_t preview = std::min(snapshot.size(), kPreview);
    for (std::size_t index = 0; index < preview; ++index) {
        const xieqian::core::Participant &participant = snapshot[index];
        const double base = index < baseWeights.size() ? baseWeights[index] : 0.0;
        qDebug().noquote()
            << QStringLiteral("[WEIGHT]   %1 | drawCount=%2 | streak=%3 | base=%4 | effective=%5")
                   .arg(QString::fromStdString(participant.name))
                   .arg(participant.drawCount)
                   .arg(participant.streak)
                   .arg(QString::number(base, 'f', 3))
                   .arg(QString::number(participant.weight, 'f', 6));
    }
    if (snapshot.size() > preview) {
        qDebug().noquote() << QStringLiteral("[WEIGHT]   ... %1 more")
                                  .arg(snapshot.size() - preview);
    }
}

void BackendBridge::logWinnerWeights(const std::vector<std::string> &winnerIds) const
{
    if (!dynamicWeights_ || winnerIds.empty()) {
        return;
    }

    for (const std::string &id : winnerIds) {
        for (std::size_t index = 0; index < roster_->size(); ++index) {
            const xieqian::core::Participant &participant = roster_->at(index);
            if (xieqian::core::participantId(participant) != id) {
                continue;
            }
            qDebug().noquote()
                << QStringLiteral("[WEIGHT] after-draw | %1 | drawCount=%2 | streak=%3 | effective=%4")
                       .arg(QString::fromStdString(participant.name))
                       .arg(participant.drawCount)
                       .arg(participant.streak)
                       .arg(QString::number(xieqian::core::dynamicWeight(participant), 'f', 6));
            break;
        }
    }
}

void BackendBridge::recordDraw(const std::vector<xieqian::core::Participant> &winners)
{
    if (winners.empty()) {
        return;
    }

    const QString time = QDateTime::currentDateTime().toString(QStringLiteral("yyyy-MM-dd HH:mm:ss"));
    std::vector<std::string> ids;
    ids.reserve(winners.size());
    for (const xieqian::core::Participant &winner : winners) {
        const HistoryEntry entry{QString::fromStdString(winner.name), time};
        history_.push_back(entry);
        pendingHistory_.push_back(entry);
        ids.push_back(xieqian::core::participantId(winner));
    }

    roster_->recordWins(ids);
    // 中奖者的 drawCount/streak 已更新，打出写回后的有效权重作为动态权重生效的凭据
    logWinnerWeights(ids);
    saveState();
    emit historyUpdated();
    emit rosterUpdated();
}

void BackendBridge::appendHistory(const QString &name)
{
    const QString trimmed = name.trimmed();
    if (trimmed.isEmpty()) {
        return;
    }

    const QString time = QDateTime::currentDateTime().toString(QStringLiteral("yyyy-MM-dd HH:mm:ss"));
    const HistoryEntry entry{trimmed, time};
    history_.push_back(entry);
    pendingHistory_.push_back(entry);
    saveState();
    emit historyUpdated();
}

QVariantList BackendBridge::getHistory()
{
    QVariantList history;
    for (auto entry = history_.rbegin(); entry != history_.rend(); ++entry) {
        QVariantMap record;
        record.insert(QStringLiteral("name"), entry->name);
        record.insert(QStringLiteral("time"), entry->time);
        history.append(record);
    }
    return history;
}

void BackendBridge::clearHistory()
{
    if (history_.empty() && pendingHistory_.isEmpty()) {
        return;
    }

    history_.clear();
    pendingHistory_.clear();
    historyRewritePending_ = true;
    saveState();
    emit historyUpdated();
}

void BackendBridge::clearAllData()
{
    // 只抹掉名单与历史；AI 配置、自定义转盘与偏好设置属于用户资产，必须保留
    roster_->clear();
    invalidateRosterIndex();
    history_.clear();
    pendingHistory_.clear();
    historyRewritePending_ = true;
    drawEngine_->clearDrawnHistory();

    saveState();
    emit rosterUpdated();
    emit historyUpdated();
}

void BackendBridge::resetDrawStats()
{
    drawEngine_->clearDrawnHistory();
    roster_->resetDrawStats();
    saveState();
    emit rosterUpdated();
}

// ─────────────────────────────────────────────────────────────
// 名单
// ─────────────────────────────────────────────────────────────

void BackendBridge::requestRosterImport(const QString &filePath, const QString &requestId)
{
    lastError_.clear();

    if (filePath.isEmpty()) {
        emit rosterImportFinished(requestId, QVariantList{}, QStringLiteral("没有选择文件"));
        return;
    }

    struct ParsedRoster {
        QVariantList entries;
        QString error;
    };

    // 文件 IO、编码识别与分列都在工作线程完成；千人名单也不会卡住主线程。
    auto *watcher = new QFutureWatcher<ParsedRoster>(this);
    connect(watcher, &QFutureWatcher<ParsedRoster>::finished, this, [this, watcher, requestId]() {
        const ParsedRoster parsed = watcher->result();
        watcher->deleteLater();
        if (!parsed.error.isEmpty()) {
            lastError_ = parsed.error;
        }
        qDebug().noquote() << QStringLiteral("[IMPORT] parsed | request=%1 | entries=%2")
                                  .arg(requestId)
                                  .arg(parsed.entries.size());
        emit rosterImportFinished(requestId, parsed.entries, parsed.error);
    });

    watcher->setFuture(QtConcurrent::run([filePath]() {
        ParsedRoster parsed;
        const xieqian::ui::DecodedText decoded = xieqian::ui::decodeTextFile(filePath);
        if (!decoded.ok) {
            parsed.error = decoded.error;
            return parsed;
        }

        xieqian::core::Roster roster;
        xieqian::core::FileParser parser;
        const bool csvMode = xieqian::core::FileParser::usesCsvFormat(
            QFile::encodeName(filePath).toStdString());
        if (!parser.parseText(decoded.text.toStdString(), csvMode, roster)) {
            parsed.error = QString::fromStdString(parser.lastError());
            return parsed;
        }

        parsed.entries.reserve(static_cast<qsizetype>(roster.size()));
        for (std::size_t index = 0; index < roster.size(); ++index) {
            const xieqian::core::Participant &participant = roster.at(index);
            const QString name = QString::fromStdString(participant.name).trimmed();
            if (name.isEmpty()) {
                continue;
            }

            QVariantMap entry;
            entry.insert(QStringLiteral("name"), name);
            entry.insert(QStringLiteral("studentId"),
                         QString::fromStdString(participant.studentId).trimmed());
            entry.insert(QStringLiteral("group"), QString::fromStdString(participant.group).trimmed());
            entry.insert(QStringLiteral("weight"), participant.weight);
            parsed.entries.append(entry);
        }
        return parsed;
    }));
}

int BackendBridge::appendEntriesToRoster(const QVariantList &entries)
{
    if (entries.isEmpty()) {
        return 0;
    }

    // 同名同（或缺失）学号视为同一人；同名不同学号允许并存。
    // 用 姓名 → 已有学号 的表代替嵌套扫描，千人名单下不再 O(n²)。
    QHash<QString, QVector<QString>> existingByName;
    existingByName.reserve(static_cast<qsizetype>(roster_->size()));
    for (std::size_t index = 0; index < roster_->size(); ++index) {
        const xieqian::core::Participant &participant = roster_->at(index);
        existingByName[QString::fromStdString(participant.name)].append(
            QString::fromStdString(participant.studentId));
    }

    int added = 0;
    for (const QVariant &value : entries) {
        const QVariantMap entry = value.toMap();
        const QString name = entry.value(QStringLiteral("name")).toString().trimmed();
        const QString studentId = entry.value(QStringLiteral("studentId")).toString().trimmed();
        const QString group = entry.value(QStringLiteral("group")).toString().trimmed();
        const double rawWeight = entry.value(QStringLiteral("weight")).toDouble();
        if (name.isEmpty()) {
            continue;
        }

        bool exists = false;
        const auto known = existingByName.constFind(name);
        if (known != existingByName.constEnd()) {
            for (const QString &existingId : known.value()) {
                if (studentId.isEmpty() || existingId.isEmpty() || existingId == studentId) {
                    exists = true;
                    break;
                }
            }
        }
        if (exists) {
            continue;
        }

        xieqian::core::Participant participant;
        participant.name = name.toStdString();
        participant.studentId = studentId.toStdString();
        participant.group = group.toStdString();
        if (std::isfinite(rawWeight) && rawWeight > 0.0) {
            participant.weight = std::clamp(rawWeight, kMinWeight, kMaxWeight);
        }
        roster_->add(std::move(participant));
        existingByName[name].append(studentId);
        ++added;
    }

    if (added > 0) {
        invalidateRosterIndex();
        saveState();
        emit rosterUpdated();
    }
    return added;
}

QVariantList BackendBridge::getParticipantsWithStatus()
{
    QVariantList participants;
    for (std::size_t index = 0; index < roster_->size(); ++index) {
        const xieqian::core::Participant &participant = roster_->at(index);

        QVariantMap entry;
        entry.insert(QStringLiteral("index"), static_cast<int>(index));
        entry.insert(QStringLiteral("id"),
                     QString::fromStdString(xieqian::core::participantId(participant)));
        entry.insert(QStringLiteral("name"), QString::fromStdString(participant.name));
        entry.insert(QStringLiteral("studentId"), QString::fromStdString(participant.studentId));
        entry.insert(QStringLiteral("group"), QString::fromStdString(participant.group));
        entry.insert(QStringLiteral("enabled"), participant.enabled);
        entry.insert(QStringLiteral("weight"), participant.weight);
        // 转盘使用的权重：非加权策略下恒为 1，加权策略下计入衰减，确保扇区宽度等于真实概率
        entry.insert(QStringLiteral("effectiveWeight"), effectiveWeight(participant));
        entry.insert(QStringLiteral("drawCount"), participant.drawCount);
        entry.insert(QStringLiteral("streak"), participant.streak);
        entry.insert(QStringLiteral("isDrawn"), drawEngine_->isDrawn(participant));
        participants.append(entry);
    }
    return participants;
}

void BackendBridge::toggleParticipantStatus(int index)
{
    if (index < 0 || static_cast<std::size_t>(index) >= roster_->size()) {
        return;
    }

    const auto position = static_cast<std::size_t>(index);
    roster_->setEnabled(position, !roster_->at(position).enabled);
    saveState();
    emit rosterUpdated();
}

void BackendBridge::updateParticipantWeight(const QString &id, double weight)
{
    if (id.isEmpty() || !std::isfinite(weight) || weight <= 0.0) {
        return;
    }

    // 与界面上的输入限制保持一致，越界值直接夹紧而不是静默丢弃
    const double clamped = std::clamp(weight, kMinWeight, kMaxWeight);
    const std::string key = id.toStdString();
    for (std::size_t index = 0; index < roster_->size(); ++index) {
        if (xieqian::core::participantId(roster_->at(index)) == key) {
            roster_->setWeight(index, clamped);
            saveState();
            emit rosterUpdated();
            return;
        }
    }
}

bool BackendBridge::removeParticipant(const QString &id)
{
    if (id.isEmpty()) {
        return false;
    }

    const std::string key = id.toStdString();
    for (std::size_t index = 0; index < roster_->size(); ++index) {
        if (xieqian::core::participantId(roster_->at(index)) == key) {
            roster_->removeAt(index);
            invalidateRosterIndex();
            saveState();
            emit rosterUpdated();
            return true;
        }
    }
    return false;
}

int BackendBridge::applyScoreWeights(const QVariantList &entries)
{
    struct ScoreEntry {
        QString name;
        double score = 0.0;
    };

    std::vector<ScoreEntry> scored;
    for (const QVariant &value : entries) {
        const QVariantMap entry = value.toMap();
        const QString name = entry.value(QStringLiteral("name")).toString().trimmed();
        const double score = entry.value(QStringLiteral("score")).toDouble();
        if (name.isEmpty() || !std::isfinite(score)) {
            continue;
        }
        scored.push_back(ScoreEntry{name, score});
    }

    if (scored.empty()) {
        return 0;
    }

    std::sort(scored.begin(), scored.end(), [](const ScoreEntry &left, const ScoreEntry &right) {
        return left.score > right.score;
    });

    // 按名次线性映射：最高分 5.0，最低分 0.5
    std::vector<std::pair<QString, double>> weights;
    weights.reserve(scored.size());
    for (std::size_t rank = 0; rank < scored.size(); ++rank) {
        const double ratio = scored.size() > 1
                                 ? static_cast<double>(rank) /
                                       static_cast<double>(scored.size() - 1)
                                 : 0.0;
        weights.emplace_back(scored[rank].name, 5.0 - 4.5 * ratio);
    }

    // 先算出每个名单成员的目标权重，确认至少有一人匹配后再统一落盘：
    // 否则“成绩单一个人都没匹配上”时，会把全体静默改成最低权重却不提示。
    std::vector<double> targets(roster_->size(), kLowestScoreWeight);
    int updated = 0;
    // 全员重算：成绩单上的人按名次拿权重，没出现在成绩单上的人压到最低档，
    // 否则旧权重会留在池子里把刚刚算好的比例打破。
    for (std::size_t index = 0; index < roster_->size(); ++index) {
        const QString name = QString::fromStdString(roster_->at(index).name);
        const auto match = std::find_if(weights.begin(), weights.end(),
                                        [&name](const std::pair<QString, double> &entry) {
                                            return entry.first == name;
                                        });
        if (match != weights.end()) {
            targets[index] = match->second;
            ++updated;
        }
    }

    if (updated == 0) {
        return 0;
    }

    for (std::size_t index = 0; index < roster_->size(); ++index) {
        roster_->setWeight(index, targets[index]);
    }

    saveState();
    emit rosterUpdated();
    return updated;
}

// ─────────────────────────────────────────────────────────────
// 自定义转盘
// ─────────────────────────────────────────────────────────────

bool BackendBridge::saveCustomWheel(const QString &name, const QVariantList &options)
{
    const QString wheelName = name.trimmed();
    if (wheelName.isEmpty()) {
        return false;
    }

    QStringList wheelOptions;
    for (const QVariant &value : options) {
        const QString option = value.toString().trimmed();
        if (!option.isEmpty() && !wheelOptions.contains(option)) {
            wheelOptions.append(option);
        }
    }

    if (wheelOptions.size() < 2) {
        return false;
    }

    const auto existing = std::find_if(customWheels_.begin(), customWheels_.end(),
                                       [&wheelName](const CustomWheel &wheel) {
                                           return wheel.name == wheelName;
                                       });
    if (existing != customWheels_.end()) {
        existing->options = wheelOptions;
    } else {
        customWheels_.push_back(CustomWheel{wheelName, wheelOptions});
    }

    activeWheelName_ = wheelName;
    saveState();
    emit customWheelsChanged();
    return true;
}

bool BackendBridge::removeCustomWheel(const QString &name)
{
    const QString wheelName = name.trimmed();
    if (wheelName.isEmpty()) {
        return false;
    }

    const auto wheel = std::find_if(customWheels_.begin(), customWheels_.end(),
                                    [&wheelName](const CustomWheel &entry) {
                                        return entry.name == wheelName;
                                    });
    if (wheel == customWheels_.end()) {
        return false;
    }

    customWheels_.erase(wheel);
    if (activeWheelName_ == wheelName) {
        activeWheelName_ = customWheels_.empty() ? QString() : customWheels_.back().name;
    }

    saveState();
    emit customWheelsChanged();
    return true;
}

QVariantList BackendBridge::customWheels() const
{
    QVariantList wheels;
    for (const CustomWheel &wheel : customWheels_) {
        QVariantList options;
        for (const QString &option : wheel.options) {
            options.append(option);
        }

        QVariantMap entry;
        entry.insert(QStringLiteral("name"), wheel.name);
        entry.insert(QStringLiteral("options"), options);
        wheels.append(entry);
    }
    return wheels;
}

QString BackendBridge::lastSelectedWheel() const
{
    return lastSelectedWheel_;
}

void BackendBridge::setLastSelectedWheel(const QString &name)
{
    const QString key = name.trimmed();
    if (lastSelectedWheel_ == key) {
        return;
    }

    lastSelectedWheel_ = key;
    saveState();
}

// ─────────────────────────────────────────────────────────────
// 设置与 AI 配置
// ─────────────────────────────────────────────────────────────

int BackendBridge::rosterCount() const
{
    return static_cast<int>(roster_->size());
}

int BackendBridge::drawCount() const
{
    return drawCount_;
}

int BackendBridge::drawStrategy() const
{
    return static_cast<int>(drawStrategy_);
}

bool BackendBridge::soundEnabled() const
{
    return soundEnabled_;
}

void BackendBridge::setSoundEnabled(bool enabled)
{
    if (soundEnabled_ == enabled) {
        return;
    }

    soundEnabled_ = enabled;
    saveState();
    qInfo() << "sound enabled:" << enabled;
    emit soundEnabledChanged();
}

bool BackendBridge::motionEnabled() const
{
    return motionEnabled_;
}

void BackendBridge::setMotionEnabled(bool enabled)
{
    if (motionEnabled_ == enabled) {
        return;
    }

    motionEnabled_ = enabled;
    saveState();
    qInfo() << "motion enabled:" << enabled;
    emit motionEnabledChanged();
}

AiManager *BackendBridge::aiManager() const
{
    return aiManager_.get();
}

bool BackendBridge::dynamicWeights() const
{
    return dynamicWeights_;
}

void BackendBridge::setDynamicWeights(bool enabled)
{
    if (dynamicWeights_ == enabled) {
        return;
    }

    dynamicWeights_ = enabled;

    // 动态权重只对加权策略生效；打开时显式切换到加权，让用户在设置里看得见
    if (enabled && drawStrategy_ != xieqian::core::DrawStrategy::Weighted) {
        drawStrategy_ = xieqian::core::DrawStrategy::Weighted;
        emit drawSettingsChanged();
    }

    saveState();
    emit dynamicWeightsChanged();
}

void BackendBridge::saveAIConfig(const QString &apiKey, const QString &baseUrl, const QString &model)
{
    aiApiKey_ = apiKey.trimmed();
    aiBaseUrl_ = baseUrl.trimmed();
    aiModel_ = model.trimmed();
    aiManager_->setApiConfig(aiApiKey_, aiBaseUrl_, aiModel_);
    saveState();
    emit aiConfigChanged();
}

QVariantMap BackendBridge::getAIConfig()
{
    QVariantMap config;
    config.insert(QStringLiteral("apiKey"), aiApiKey_);
    config.insert(QStringLiteral("baseUrl"), aiBaseUrl_);
    config.insert(QStringLiteral("model"), aiModel_);
    return config;
}

bool BackendBridge::hasAIConfig() const
{
    return aiManager_ != nullptr && aiManager_->hasApiKey();
}

bool BackendBridge::isFirstRun() const
{
    return !firstRunSeen_;
}

void BackendBridge::markFirstRunSeen()
{
    if (firstRunSeen_) {
        return;
    }
    firstRunSeen_ = true;
    saveState();
}

bool BackendBridge::storageReady() const
{
    return storageReady_;
}

QString BackendBridge::storageError() const
{
    return storageError_;
}

QString BackendBridge::lastError() const
{
    return lastError_;
}

qint64 BackendBridge::monotonicMilliseconds() const
{
    // QElapsedTimer 基于性能计数器，不受系统时间调整影响；进程内单调即可满足倒计时需求
    static QElapsedTimer clock;
    if (!clock.isValid()) {
        clock.start();
    }
    return clock.elapsed();
}

QString BackendBridge::qtVersion() const
{
    return QString::fromLatin1(qVersion());
}

QString BackendBridge::buildTimestamp() const
{
    return QStringLiteral(__DATE__ " " __TIME__);
}

int BackendBridge::schemaVersion() const
{
    if (!database_.isValid() || !database_.isOpen()) {
        return 0;
    }

    QSqlQuery query(database_);
    if (query.exec(QStringLiteral("PRAGMA user_version")) && query.next()) {
        return query.value(0).toInt();
    }
    return 0;
}

// ─────────────────────────────────────────────────────────────
// 文件对话框与导入导出
// ─────────────────────────────────────────────────────────────

QString BackendBridge::chooseRosterFilePath()
{
    return QFileDialog::getOpenFileName(
        nullptr, QStringLiteral("选择名单文件"), QString(),
        QStringLiteral("名单文件 (*.csv *.txt);;CSV 文件 (*.csv);;文本文件 (*.txt)"));
}

QString BackendBridge::chooseRosterImagePath()
{
    return QFileDialog::getOpenFileName(nullptr, QStringLiteral("选择名单图片"), QString(),
                                        QStringLiteral("图片文件 (*.png *.jpg *.jpeg *.webp *.bmp)"));
}

QString BackendBridge::chooseBackupPath()
{
    return QFileDialog::getSaveFileName(nullptr, QStringLiteral("备份数据"),
                                        QStringLiteral("xieqian-backup.json"),
                                        QStringLiteral("JSON Files (*.json)"));
}

QString BackendBridge::chooseRestorePath()
{
    return QFileDialog::getOpenFileName(
        nullptr, QStringLiteral("恢复数据"), QString(),
        QStringLiteral("备份文件 (*.json *.db);;JSON 备份 (*.json);;SQLite 备份 (*.db)"));
}

bool BackendBridge::exportData(const QString &filePath)
{
    lastError_.clear();
    if (filePath.isEmpty()) {
        lastError_ = QStringLiteral("没有选择备份路径");
        return false;
    }

    QString path = filePath;
    if (!path.endsWith(QStringLiteral(".json"), Qt::CaseInsensitive)) {
        path += QStringLiteral(".json");
    }

    // QSaveFile 先写临时文件再原子替换，导出中途失败不会破坏已有备份
    QSaveFile file(path);
    if (!file.open(QIODevice::WriteOnly)) {
        lastError_ = QStringLiteral("无法写入备份文件：%1").arg(path);
        return false;
    }

    const QByteArray payload = QJsonDocument(stateToJson()).toJson(QJsonDocument::Indented);
    if (file.write(payload) != payload.size()) {
        lastError_ = QStringLiteral("写入备份文件失败：%1").arg(path);
        file.cancelWriting();
        return false;
    }

    if (!file.commit()) {
        lastError_ = QStringLiteral("保存备份文件失败：%1").arg(path);
        return false;
    }

    return true;
}

bool BackendBridge::buildDatabaseFromState(const QString &dbPath, const QJsonObject &root,
                                           QString &error)
{
    QFile::remove(dbPath);
    removeSqliteSidecars(dbPath);

    const QString connection = QStringLiteral("xieqian_restore_build");
    if (QSqlDatabase::contains(connection)) {
        QSqlDatabase::removeDatabase(connection);
    }

    bool ok = false;
    {
        QSqlDatabase restored = QSqlDatabase::addDatabase(QStringLiteral("QSQLITE"), connection);
        restored.setDatabaseName(dbPath);
        if (!restored.open()) {
            error = QStringLiteral("无法创建恢复数据库：%1").arg(restored.lastError().text());
            restored = QSqlDatabase();
        } else {
            // 借主连接指针把已解析的 JSON 写进临时库，写完立即释放文件句柄
            database_ = restored;
            storageReady_ = true;
            applyData(root);
            if (!ensureSchema()) {
                error = storageError_.isEmpty() ? QStringLiteral("初始化恢复数据库失败")
                                                : storageError_;
            } else if (!writeState()) {
                error = storageError_.isEmpty() ? QStringLiteral("写入恢复数据失败")
                                                : storageError_;
            } else {
                ok = true;
            }

            // 关闭前先把 WAL 合并回主库：随后要按文件字节把这份临时库复制成
            // data.db，留在 -wal 里的新写入不会被带走（否则导入的数据会丢）
            {
                QSqlQuery checkpoint(database_);
                checkpoint.exec(QStringLiteral("PRAGMA wal_checkpoint(TRUNCATE)"));
            }
            database_.close();
            database_ = QSqlDatabase();
            storageReady_ = false;
            restored = QSqlDatabase();
        }
    }
    QSqlDatabase::removeDatabase(connection);

    if (!ok) {
        QFile::remove(dbPath);
        removeSqliteSidecars(dbPath);
    }
    return ok;
}

bool BackendBridge::replaceDatabaseFromFile(const QString &sourcePath, QString &error)
{
    const QString dbPath = dataFilePath();
    QDir().mkpath(QFileInfo(dbPath).absolutePath());

    if (QFileInfo(sourcePath).absoluteFilePath() == QFileInfo(dbPath).absoluteFilePath()) {
        if (!openDatabase() || !ensureSchema() || !readState()) {
            // 失败时不留半开连接：不 close 会一直占着 data.db 的文件句柄
            closeDatabase();
            error = QStringLiteral("数据库无法读取，请确认文件未被占用");
            return false;
        }
        return true;
    }

    const QString backupPath = dbPath + QStringLiteral(".restore-backup");
    QFile::remove(backupPath);
    const bool hadCurrent = QFile::exists(dbPath);

    // Windows 上 QFile::copy 不会覆盖已有文件，先把旧库改名释放路径
    if (hadCurrent && !QFile::rename(dbPath, backupPath)) {
        error = QStringLiteral("当前数据库文件被占用，无法覆盖。请关闭其它撷签窗口后重试");
        (void)openDatabase();
        (void)ensureSchema();
        (void)readState();
        return false;
    }
    removeSqliteSidecars(dbPath);

    if (!QFile::copy(sourcePath, dbPath)) {
        if (hadCurrent) {
            QFile::rename(backupPath, dbPath);
        } else {
            QFile::remove(dbPath);
        }
        error = QStringLiteral("无法覆盖数据库文件，请检查数据目录是否可写或文件是否被占用");
        (void)openDatabase();
        (void)ensureSchema();
        (void)readState();
        return false;
    }

    if (!openDatabase() || !ensureSchema() || !readState()) {
        closeDatabase();
        QFile::remove(dbPath);
        removeSqliteSidecars(dbPath);
        if (hadCurrent) {
            QFile::rename(backupPath, dbPath);
        }
        error = QStringLiteral("备份数据库格式不正确或无法读取，已恢复到原数据");
        (void)openDatabase();
        (void)ensureSchema();
        (void)readState();
        return false;
    }

    if (hadCurrent) {
        QFile::remove(backupPath);
    }
    return true;
}

bool BackendBridge::importData(const QString &filePath)
{
    lastError_.clear();
    if (filePath.isEmpty()) {
        lastError_ = QStringLiteral("没有选择备份文件");
        return false;
    }

    const bool sqliteBackup = looksLikeSqliteDatabase(filePath);
    QJsonObject root;
    if (!sqliteBackup) {
        QFile file(filePath);
        if (!file.open(QIODevice::ReadOnly)) {
            lastError_ = QStringLiteral("无法读取备份文件：%1（文件可能被占用或没有权限）").arg(filePath);
            return false;
        }

        const QJsonDocument document = QJsonDocument::fromJson(file.readAll());
        file.close();

        if (document.isNull() || !document.isObject() || !hasStateArrays(document.object())) {
            lastError_ = QStringLiteral("备份文件格式不正确：不是有效的撷签 JSON 备份");
            return false;
        }
        root = document.object();
    }

    // 恢复前先停止延迟落盘并合并 WAL，确保所有句柄都已释放
    if (saveTimer_ != nullptr) {
        saveTimer_->stop();
    }
    if (dirty_) {
        (void)writeState();
    }
    if (database_.isValid() && database_.isOpen()) {
        QSqlQuery checkpoint(database_);
        checkpoint.exec(QStringLiteral("PRAGMA wal_checkpoint(TRUNCATE)"));
    }
    closeDatabase();

    bool restored = false;
    if (sqliteBackup) {
        restored = replaceDatabaseFromFile(filePath, lastError_);
    } else {
        const QString tempPath = dataFilePath() + QStringLiteral(".restore-tmp");
        QFile::remove(tempPath);
        removeSqliteSidecars(tempPath);

        if (!buildDatabaseFromState(tempPath, root, lastError_)) {
            QFile::remove(tempPath);
            removeSqliteSidecars(tempPath);
            // 临时库构建失败时回到原数据库，避免内存里留下半套数据
            (void)openDatabase();
            (void)ensureSchema();
            (void)readState();
            return false;
        }

        restored = replaceDatabaseFromFile(tempPath, lastError_);
        QFile::remove(tempPath);
        removeSqliteSidecars(tempPath);
    }

    if (!restored) {
        return false;
    }

    emit rosterUpdated();
    emit historyUpdated();
    emit customWheelsChanged();
    emit aiConfigChanged();
    emit soundEnabledChanged();
    emit motionEnabledChanged();
    emit drawSettingsChanged();
    emit dynamicWeightsChanged();
    return true;
}

QJsonObject BackendBridge::stateToJson() const
{
    QJsonArray roster;
    for (std::size_t index = 0; index < roster_->size(); ++index) {
        const xieqian::core::Participant &participant = roster_->at(index);

        QJsonObject entry;
        entry.insert(QStringLiteral("name"), QString::fromStdString(participant.name));
        entry.insert(QStringLiteral("studentId"), QString::fromStdString(participant.studentId));
        entry.insert(QStringLiteral("group"), QString::fromStdString(participant.group));
        entry.insert(QStringLiteral("enabled"), participant.enabled);
        entry.insert(QStringLiteral("weight"), participant.weight);
        entry.insert(QStringLiteral("drawCount"), participant.drawCount);
        entry.insert(QStringLiteral("streak"), participant.streak);
        roster.append(entry);
    }

    QJsonArray history;
    for (const HistoryEntry &record : history_) {
        QJsonObject entry;
        entry.insert(QStringLiteral("name"), record.name);
        entry.insert(QStringLiteral("time"), record.time);
        history.append(entry);
    }

    QJsonArray customWheels;
    for (const CustomWheel &wheel : customWheels_) {
        QJsonObject entry;
        entry.insert(QStringLiteral("name"), wheel.name);
        entry.insert(QStringLiteral("options"), QJsonArray::fromStringList(wheel.options));
        customWheels.append(entry);
    }

    // 零信任：备份文件绝不携带 API Key，避免“发个备份就把密钥发出去”
    QJsonObject aiConfig;
    aiConfig.insert(QStringLiteral("apiKey"), QString());
    aiConfig.insert(QStringLiteral("baseUrl"), aiBaseUrl_);
    aiConfig.insert(QStringLiteral("model"), aiModel_);

    QJsonObject root;
    root.insert(QStringLiteral("schemaVersion"), 2);
    root.insert(QStringLiteral("roster"), roster);
    root.insert(QStringLiteral("history"), history);
    root.insert(QStringLiteral("customWheels"), customWheels);
    root.insert(QStringLiteral("activeWheel"), activeWheelName_);
    root.insert(QStringLiteral("lastSelectedWheel"), lastSelectedWheel_);
    root.insert(QStringLiteral("aiConfig"), aiConfig);
    root.insert(QStringLiteral("soundEnabled"), soundEnabled_);
    root.insert(QStringLiteral("motionEnabled"), motionEnabled_);
    root.insert(QStringLiteral("dynamicWeights"), dynamicWeights_);
    root.insert(QStringLiteral("drawCount"), drawCount_);
    root.insert(QStringLiteral("drawStrategy"), static_cast<int>(drawStrategy_));
    return root;
}

void BackendBridge::applyData(const QJsonObject &root)
{
    roster_->clear();
    invalidateRosterIndex();
    for (const QJsonValue &value : root.value(QStringLiteral("roster")).toArray()) {
        const QJsonObject entry = value.toObject();

        xieqian::core::Participant participant;
        participant.name = entry.value(QStringLiteral("name")).toString().toStdString();
        participant.studentId = entry.value(QStringLiteral("studentId")).toString().toStdString();
        participant.group = entry.value(QStringLiteral("group")).toString().toStdString();
        participant.enabled = entry.value(QStringLiteral("enabled")).toBool(true);
        participant.weight = entry.value(QStringLiteral("weight")).toDouble(1.0);
        participant.drawCount = entry.value(QStringLiteral("drawCount")).toInt(0);
        participant.streak = entry.value(QStringLiteral("streak")).toInt(0);

        if (!participant.name.empty()) {
            roster_->add(std::move(participant));
        }
    }

    history_.clear();
    pendingHistory_.clear();
    for (const QJsonValue &value : root.value(QStringLiteral("history")).toArray()) {
        const QJsonObject entry = value.toObject();
        const QString name = entry.value(QStringLiteral("name")).toString();
        if (name.isEmpty()) {
            continue;
        }

        history_.push_back(HistoryEntry{name, entry.value(QStringLiteral("time")).toString()});
    }
    historyRewritePending_ = true;

    customWheels_.clear();
    for (const QJsonValue &value : root.value(QStringLiteral("customWheels")).toArray()) {
        const QJsonObject entry = value.toObject();
        const QString name = entry.value(QStringLiteral("name")).toString().trimmed();
        if (name.isEmpty()) {
            continue;
        }

        QStringList options;
        for (const QJsonValue &option : entry.value(QStringLiteral("options")).toArray()) {
            const QString text = option.toString().trimmed();
            if (!text.isEmpty() && !options.contains(text)) {
                options.append(text);
            }
        }

        if (options.size() >= 2) {
            customWheels_.push_back(CustomWheel{name, options});
        }
    }

    activeWheelName_ = root.value(QStringLiteral("activeWheel")).toString().trimmed();
    const auto active = std::find_if(customWheels_.begin(), customWheels_.end(),
                                     [this](const CustomWheel &wheel) {
                                         return wheel.name == activeWheelName_;
                                     });
    if (active == customWheels_.end()) {
        activeWheelName_ = customWheels_.empty() ? QString() : customWheels_.back().name;
    }

    const QJsonObject aiConfig = root.value(QStringLiteral("aiConfig")).toObject();
    QString importedKey = aiConfig.value(QStringLiteral("apiKey")).toString().trimmed();
    QString importedBase = aiConfig.value(QStringLiteral("baseUrl")).toString().trimmed();
    QString importedModel = aiConfig.value(QStringLiteral("model")).toString().trimmed();

    // 1.0.7.9 及更早把 AI 配置平铺在根节点，迁移旧备份时仍能读回
    if (importedKey.isEmpty() && importedBase.isEmpty()) {
        importedKey = root.value(QStringLiteral("aiApiKey")).toString().trimmed();
        importedBase = root.value(QStringLiteral("aiBaseUrl")).toString().trimmed();
    }

    // 备份默认不含 Key；导入时若为空则保留用户当前配置
    if (!importedKey.isEmpty()) {
        aiApiKey_ = importedKey;
    }
    if (!importedBase.isEmpty()) {
        aiBaseUrl_ = importedBase;
    }
    if (!importedModel.isEmpty()) {
        aiModel_ = importedModel;
    }

    lastSelectedWheel_ = root.value(QStringLiteral("lastSelectedWheel")).toString().trimmed();

    soundEnabled_ = root.value(QStringLiteral("soundEnabled")).toBool(true);
    motionEnabled_ = root.value(QStringLiteral("motionEnabled")).toBool(true);
    dynamicWeights_ = root.value(QStringLiteral("dynamicWeights")).toBool(false);

    drawCount_ = std::clamp(root.value(QStringLiteral("drawCount")).toInt(1),
                            kMinDrawCount, kMaxDrawCount);
    const int rawStrategy = root.value(QStringLiteral("drawStrategy")).toInt(0);
    drawStrategy_ = static_cast<xieqian::core::DrawStrategy>(std::clamp(rawStrategy, 0, 2));
    if (drawStrategy_ != xieqian::core::DrawStrategy::Weighted) {
        dynamicWeights_ = false;
    }

    drawEngine_->clearDrawnHistory();
    aiManager_->setApiConfig(aiApiKey_, aiBaseUrl_, aiModel_);
}
