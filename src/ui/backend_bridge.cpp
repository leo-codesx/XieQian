#include "backend_bridge.h"

#include <algorithm>
#include <chrono>
#include <cmath>
#include <cstdint>
#include <limits>
#include <string>
#include <utility>

#include <QCoreApplication>
#include <QCryptographicHash>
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
#include <QRandomGenerator>
#include <QSaveFile>
#include <QSettings>
#include <QSqlError>
#include <QSqlQuery>
#include <QStandardPaths>
#include <QTemporaryFile>
#include <QThread>
#include <QTimer>
#include <QUuid>
#include <QVariantMap>

#include <QtConcurrent/QtConcurrentRun>

#if defined(Q_OS_WIN)
#ifndef NOMINMAX
#define NOMINMAX
#endif
#include <windows.h>
#include <psapi.h>
#endif
#if defined(Q_OS_LINUX) || defined(Q_OS_ANDROID)
#include <unistd.h>
#endif

#include "storage_support.h"
#include "text_decoder.h"
#include "xieqian/core/io/file_parser.h"

namespace {

constexpr int kMinDrawCount = 1;
constexpr int kMaxDrawCount = 10;
constexpr int kSaveDebounceMs = 220;
constexpr int kSchemaVersion = 4;
constexpr auto kConnectionName = "xieqian_state";

// 历史只保留最近 N 条，避免 data.db 无界增长；单次抽奖/导入后按批裁剪。
constexpr int kHistoryRetentionLimit = 10000;
// 祈愿记录：DB 与内存保留最近 1000 条；genshinHistory() 只返回最近 100 条（倒序）。
constexpr int kGenshinHistoryRetentionLimit = 1000;
constexpr int kGenshinRecentHistoryLimit = 100;
// 权重快照超过该规模只记录摘要，避免单条历史膨胀到 MB 级（方案允许）。
constexpr int kFullSnapshotLimit = 1000;

// ── 流畅性（V1.3.0）──
// WAL 主动治理：每 50 次写事务排队一次；WAL > 8MB 先 FULL，仍超阈值再 TRUNCATE；否则 PASSIVE。
constexpr int kCheckpointEveryWrites = 50;
constexpr qint64 kWalCheckpointThresholdBytes = 8LL * 1024LL * 1024LL;
constexpr int kMaintenanceIntervalMs = 5000;
// 轻量 RSS 监控：15s 轮询，超过 300MB 发 memoryPressure（跨阈值去重，回落到 280MB 以下重新武装）。
constexpr int kMemoryPollIntervalMs = 15000;
constexpr int kMemoryPressureThresholdMb = 300;
constexpr int kMemoryPressureRearmMb = 280;
// 启动 quick_check 主线程最多等待时长；超时后乐观放行，结果回来再走 finishHealthCheck。
constexpr int kHealthCheckWaitMs = 80;

// ── 历史审计列（v1.2.8 / schema 3）──
constexpr auto kHistorySelect =
    "SELECT name, created_at, draw_batch, pick_index, strategy, random_value, total_weight, "
    "picked_weight, weight_snapshot, pool_size, pool_digest, fallback FROM history ORDER BY id ASC";

// 旧的 Config 表键名：仅用于首次升级时迁移到 config.json。
constexpr auto kCfgLegacySound = "sound_enabled";
constexpr auto kCfgLegacyMotion = "motion_enabled";
constexpr auto kCfgLegacyDynamic = "dynamic_weights";
constexpr auto kCfgLegacyDrawCount = "draw_count";
constexpr auto kCfgLegacyDrawStrategy = "draw_strategy";
constexpr auto kCfgLegacyActiveWheel = "active_wheel";
constexpr auto kCfgLegacyLastWheel = "last_selected_wheel";
constexpr auto kCfgLegacyCustomWheels = "custom_wheels";
constexpr auto kCfgLegacyFirstRunSeen = "first_run_seen";
constexpr auto kConfigVersion = 1;

// 生产环境的密码学随机源：抽奖每次 r 都直接来自操作系统熵源。
class QtRandomSource final : public xieqian::core::RandomSource
{
public:
    std::uint64_t nextUInt64() override
    {
        return QRandomGenerator::system()->generate64();
    }
};

bool hasStateArrays(const QJsonObject &root)
{
    return root.value(QStringLiteral("roster")).isArray() &&
           root.value(QStringLiteral("history")).isArray();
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

void removeSqliteSidecars(const QString &dbPath)
{
    QFile::remove(dbPath + QStringLiteral("-wal"));
    QFile::remove(dbPath + QStringLiteral("-shm"));
    QFile::remove(dbPath + QStringLiteral("-journal"));
}

bool tableExists(QSqlDatabase database, const QString &table)
{
    QSqlQuery query(database);
    query.prepare(QStringLiteral(
        "SELECT name FROM sqlite_master WHERE type = 'table' AND name = ?"));
    query.addBindValue(table);
    if (!query.exec()) {
        return false;
    }
    return query.next();
}

bool tableHasColumn(QSqlDatabase database, const QString &table, const QString &column)
{
    QSqlQuery query(database);
    if (!query.exec(QStringLiteral("PRAGMA table_info(%1)").arg(table))) {
        return false;
    }
    while (query.next()) {
        if (query.value(1).toString() == column) {
            return true;
        }
    }
    return false;
}

qint64 clampMilli(qint64 value, qint64 minimum = 0)
{
    return std::clamp(value, minimum, static_cast<qint64>(xieqian::core::kMaxWeightMilli));
}

qint64 weightMilliFromJson(const QJsonObject &entry)
{
    if (entry.contains(QStringLiteral("weightMilli"))) {
        return clampMilli(static_cast<qint64>(std::llround(entry.value(QStringLiteral("weightMilli")).toDouble())));
    }
    const double legacy = entry.value(QStringLiteral("weight")).toDouble(1.0);
    if (!std::isfinite(legacy)) {
        return xieqian::core::kWeightScale;
    }
    return clampMilli(static_cast<qint64>(std::llround(legacy * xieqian::core::kWeightScale)));
}

QString normalizedTimestamp()
{
    return QDateTime::currentDateTime().toString(QStringLiteral("yyyy-MM-dd HH:mm:ss"));
}

// 事务活动标记：写事务期间置位，供 runStorageMaintenance 兜底拒绝在事务中 checkpoint。
// 本类所有写事务都在主线程同步完成，正常情况下维护任务只会从事件循环进入。
struct TransactionFlag {
    bool &flag;

    explicit TransactionFlag(bool &target) : flag(target) { flag = true; }
    ~TransactionFlag() { flag = false; }
    TransactionFlag(const TransactionFlag &) = delete;
    TransactionFlag &operator=(const TransactionFlag &) = delete;
};

// 轻量进程常驻内存（RSS，MB）：Linux 读 /proc/self/statm 的 resident 页数；
// Windows 用 GetProcessMemoryInfo 的 WorkingSetSize（CMake 需链接 psapi）；
// 其它平台返回 0，不启用内存阈值告警。任何失败都返回 0，不抛异常、不阻塞。
int readProcessRssMb()
{
#if defined(Q_OS_LINUX) || defined(Q_OS_ANDROID)
    QFile file(QStringLiteral("/proc/self/statm"));
    if (!file.open(QIODevice::ReadOnly)) {
        return 0;
    }
    const QByteArray line = file.readLine(256);
    file.close();
    // statm 字段：size resident shared text lib data dt（单位：页）。
    const QList<QByteArray> fields = line.simplified().split(' ');
    if (fields.size() < 2) {
        return 0;
    }
    bool ok = false;
    const qint64 residentPages = fields.at(1).toLongLong(&ok);
    if (!ok || residentPages <= 0) {
        return 0;
    }
    const long pageSize = ::sysconf(_SC_PAGESIZE);
    if (pageSize <= 0) {
        return 0;
    }
    const qint64 bytes = residentPages * static_cast<qint64>(pageSize);
    return static_cast<int>(bytes / (1024LL * 1024LL));
#elif defined(Q_OS_WIN)
    PROCESS_MEMORY_COUNTERS counters{};
    if (!::GetProcessMemoryInfo(::GetCurrentProcess(), &counters, sizeof(counters))) {
        return 0;
    }
    return static_cast<int>(counters.WorkingSetSize / (1024ULL * 1024ULL));
#else
    return 0;
#endif
}

}  // namespace

BackendBridge::BackendBridge(QObject *parent)
    : QObject(parent),
      roster_(std::make_shared<xieqian::core::Roster>()),
      drawEngine_(std::make_unique<xieqian::core::DrawEngine>(std::make_unique<QtRandomSource>())),
      genshinGacha_(std::make_unique<xieqian::core::GenshinGachaStrategy>()),
      genshinRandom_(std::make_unique<QtRandomSource>())
{
    // 数据目录回退链：自定义目录 → AppData → Home → Temp，全部失败才退化到内存模式。
    if (ensureWritableDataDirectory()) {
        if (openDatabase()) {
            // config.json 很小且独立于数据库完整性检查：先同步读配置，
            // 让欢迎页/声音/动效/自定义转盘在首帧就拿到真实值，不依赖 quick_check 完成时间。
            (void)loadConfig();
            configPreloaded_ = true;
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

    saveTimer_ = new QTimer(this);
    saveTimer_->setSingleShot(true);
    saveTimer_->setInterval(kSaveDebounceMs);
    connect(saveTimer_, &QTimer::timeout, this, [this]() {
        // 兜底：若计时器恰好在动画期间到期，把落盘推迟到 setWheelSpinning(false)。
        if (wheelSpinning_) {
            deferredSave_ = true;
            return;
        }
        (void)writeState();
    });

    // 5s 轮询 WAL 增长，空闲时排队一次分级 checkpoint；动画/事务期间只记 pending。
    maintenanceTimer_ = new QTimer(this);
    maintenanceTimer_->setInterval(kMaintenanceIntervalMs);
    connect(maintenanceTimer_, &QTimer::timeout, this, [this]() {
        if (!stateLoaded_ || wheelSpinning_ || transactionActive_) {
            maintenancePending_ = true;
            return;
        }
        if (!storageReady_ || !database_.isValid() || !database_.isOpen()) {
            return;
        }
        const qint64 wal = xieqian::storage::walSizeBytes(dataFilePath());
        if (wal > 0 && wal != lastObservedWalBytes_) {
            scheduleStorageMaintenance();
        }
    });
    maintenanceTimer_->start();

    // 轻量 RSS 监控：15s 轮询；构造时先读一次，processMemoryMb 初始即可查询。
    memoryTimer_ = new QTimer(this);
    memoryTimer_->setInterval(kMemoryPollIntervalMs);
    connect(memoryTimer_, &QTimer::timeout, this, [this]() { refreshMemoryUsage(); });
    memoryTimer_->start();
    refreshMemoryUsage();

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
    // 旧连接必须先在本对象里 close + 丢弃句柄副本，再 removeDatabase。
    closeDatabase();

    const QString connection = QString::fromLatin1(kConnectionName);
    if (QSqlDatabase::contains(connection)) {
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

    QString pragmaError;
    if (!xieqian::storage::configureConnection(database_, &pragmaError)) {
        qWarning().noquote() << "[DB] pragma failed |" << pragmaError;
        // PRAGMA 失败不阻断离线使用：SQLite 会退回安全默认值；日志留痕便于排查。
    }

    storageReady_ = true;
    storageError_.clear();
    emit storageReadyChanged();
    return true;
}

void BackendBridge::closeDatabase()
{
    // QSqlDatabase 只是连接句柄的副本：Qt 要求按 close() → 丢弃本对象副本 →
    // removeDatabase() 的顺序清理，否则旧文件句柄在 Windows 上释放不掉。
    QString connection;
    if (database_.isValid()) {
        connection = database_.connectionName();
        if (database_.isOpen()) {
            database_.close();
        }
        database_ = QSqlDatabase();
    }

    if (connection.isEmpty()) {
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

    // 比当前程序更新的库不降级，避免新字段被旧程序误读。
    if (version > kSchemaVersion) {
        raiseStorageError(QStringLiteral("数据库版本（%1）高于当前程序（%2），请升级程序后再打开")
                              .arg(version)
                              .arg(kSchemaVersion));
        return false;
    }
    if (version == kSchemaVersion) {
        return true;
    }

    QString failure;
    bool ok = false;
    {
        TransactionFlag transactionFlag(transactionActive_);
        ok = xieqian::storage::runInTransaction(
            database_,
            [this, version, &failure]() -> bool {
            QSqlQuery work(database_);
            if (version < 1) {
                const QStringList statements{
                    QStringLiteral("CREATE TABLE IF NOT EXISTS roster ("
                                   "id INTEGER PRIMARY KEY AUTOINCREMENT,"
                                   "name TEXT NOT NULL,"
                                   "student_id TEXT NOT NULL DEFAULT '',"
                                   "group_name TEXT NOT NULL DEFAULT '',"
                                   "enabled INTEGER NOT NULL DEFAULT 1,"
                                   "weight_milli INTEGER NOT NULL DEFAULT 1000,"
                                   "position INTEGER NOT NULL DEFAULT 0)"),
                    QStringLiteral("CREATE TABLE IF NOT EXISTS history ("
                                   "id INTEGER PRIMARY KEY AUTOINCREMENT,"
                                   "name TEXT NOT NULL,"
                                   "created_at TEXT NOT NULL,"
                                   "draw_batch TEXT NOT NULL DEFAULT '',"
                                   "pick_index INTEGER NOT NULL DEFAULT 0,"
                                   "strategy INTEGER NOT NULL DEFAULT 0,"
                                   "random_value INTEGER NOT NULL DEFAULT 0,"
                                   "total_weight INTEGER NOT NULL DEFAULT 0,"
                                   "picked_weight INTEGER NOT NULL DEFAULT 0,"
                                   "weight_snapshot TEXT NOT NULL DEFAULT '',"
                                   "pool_size INTEGER NOT NULL DEFAULT 0,"
                                   "pool_digest TEXT NOT NULL DEFAULT '',"
                                   "fallback INTEGER NOT NULL DEFAULT 0)"),
                    QStringLiteral("CREATE TABLE IF NOT EXISTS round_state ("
                                   "participant_key TEXT PRIMARY KEY)"),
                };
                for (const QString &statement : statements) {
                    if (!work.exec(statement)) {
                        failure = work.lastError().text();
                        return false;
                    }
                }
            } else {
                // v1/v2 → v3：原地补列，不重写整表，已有名单/历史/设置全部保留。
                // 旧 schema 的 roster.weight 是 REAL，这里转换成千分位整数 weight_milli；
                // 旧 draw_count/streak 与动态权重一并停用（列保留给旧备份/回滚取证，不再读写）。
                if (!tableHasColumn(database_, QStringLiteral("roster"),
                                    QStringLiteral("weight_milli"))) {
                    if (!work.exec(QStringLiteral(
                            "ALTER TABLE roster ADD COLUMN weight_milli INTEGER NOT NULL DEFAULT 1000"))) {
                        failure = work.lastError().text();
                        return false;
                    }
                    if (!work.exec(QStringLiteral(
                            "UPDATE roster SET weight_milli = "
                            "MIN(1000000, MAX(0, CAST(ROUND(COALESCE(weight, 1.0) * 1000.0) AS INTEGER)))"))) {
                        failure = work.lastError().text();
                        return false;
                    }
                }

                const struct {
                    const char *name;
                    const char *definition;
                } historyColumns[] = {
                    {"draw_batch", "TEXT NOT NULL DEFAULT ''"},
                    {"pick_index", "INTEGER NOT NULL DEFAULT 0"},
                    {"strategy", "INTEGER NOT NULL DEFAULT 0"},
                    {"random_value", "INTEGER NOT NULL DEFAULT 0"},
                    {"total_weight", "INTEGER NOT NULL DEFAULT 0"},
                    {"picked_weight", "INTEGER NOT NULL DEFAULT 0"},
                    {"weight_snapshot", "TEXT NOT NULL DEFAULT ''"},
                    {"pool_size", "INTEGER NOT NULL DEFAULT 0"},
                    {"pool_digest", "TEXT NOT NULL DEFAULT ''"},
                    {"fallback", "INTEGER NOT NULL DEFAULT 0"},
                };
                for (const auto &column : historyColumns) {
                    const QString name = QString::fromLatin1(column.name);
                    if (tableHasColumn(database_, QStringLiteral("history"), name)) {
                        continue;
                    }
                    if (!work.exec(QStringLiteral("ALTER TABLE history ADD COLUMN %1 %2")
                                       .arg(name, QString::fromLatin1(column.definition)))) {
                        failure = work.lastError().text();
                        return false;
                    }
                }

                if (!work.exec(QStringLiteral(
                        "CREATE TABLE IF NOT EXISTS round_state (participant_key TEXT PRIMARY KEY)"))) {
                    failure = work.lastError().text();
                    return false;
                }
            }

            // v3 → v4（对 v1/v2 同样在这里一次补齐）：原神式祈愿保底与记录。
            // 与转盘/名单的 history 表完全隔离，不往 history 写任何祈愿记录。
            const QStringList genshinTables{
                QStringLiteral("CREATE TABLE IF NOT EXISTS genshin_pity ("
                               "id INTEGER PRIMARY KEY CHECK(id = 1),"
                               "pity5 INTEGER NOT NULL DEFAULT 0,"
                               "pity4 INTEGER NOT NULL DEFAULT 0,"
                               "guaranteed_up INTEGER NOT NULL DEFAULT 0,"
                               "radiance_counter INTEGER NOT NULL DEFAULT 0,"
                               "total_pulls INTEGER NOT NULL DEFAULT 0,"
                               "updated_at TEXT NOT NULL DEFAULT '')"),
                QStringLiteral("CREATE TABLE IF NOT EXISTS genshin_history ("
                               "id INTEGER PRIMARY KEY AUTOINCREMENT,"
                               "created_at TEXT NOT NULL,"
                               "name TEXT NOT NULL,"
                               "rarity INTEGER NOT NULL DEFAULT 3,"
                               "is_featured INTEGER NOT NULL DEFAULT 0,"
                               "is_capturing_radiance INTEGER NOT NULL DEFAULT 0,"
                               "pity5 INTEGER NOT NULL DEFAULT 0,"
                               "pity4 INTEGER NOT NULL DEFAULT 0)"),
            };
            for (const QString &statement : genshinTables) {
                if (!work.exec(statement)) {
                    failure = work.lastError().text();
                    return false;
                }
            }

            const QStringList indexes{
                QStringLiteral("CREATE INDEX IF NOT EXISTS idx_roster_position ON roster(position)"),
                QStringLiteral("CREATE INDEX IF NOT EXISTS idx_history_id ON history(id)"),
                QStringLiteral("CREATE INDEX IF NOT EXISTS idx_history_batch ON history(draw_batch)"),
            };
            for (const QString &statement : indexes) {
                if (!work.exec(statement)) {
                    failure = work.lastError().text();
                    return false;
                }
            }

            if (!work.exec(QStringLiteral("PRAGMA user_version = %1").arg(kSchemaVersion))) {
                failure = work.lastError().text();
                return false;
            }
            return true;
            },
            &failure);
    }

    if (!ok) {
        raiseStorageError(QStringLiteral("数据库迁移失败，已回滚：%1").arg(failure));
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
    // 仅测试用的可选延迟：让慢盘 quick_check 可复现，验证加载前不会用空内存覆盖数据库。
    const int testDelayMs =
        std::clamp(qEnvironmentVariableIntValue("XIEQIAN_TEST_HEALTH_DELAY_MS"), 0, 10000);
    healthWatcher_->setFuture(QtConcurrent::run([path, testDelayMs]() {
        if (testDelayMs > 0) {
            QThread::msleep(static_cast<unsigned long>(testDelayMs));
        }
        return xieqian::storage::quickCheck(path);
    }));

    // 主线程最多等 80ms（V1.3.0：200ms → 80ms，冷启动等待更短）；期间让事件循环继续跑，
    // 避免 UI 冻结。超时后窗口先显示，但 stateLoaded_ 仍为 false：不暴露 storageReady，
    // 禁止写盘/抽奖/祈愿；quick_check 结果回来由 finishHealthCheck 完成首次加载再放行。
    QEventLoop loop;
    QTimer probe;
    probe.setSingleShot(true);
    connect(&probe, &QTimer::timeout, &loop, &QEventLoop::quit);
    connect(healthWatcher_, &QFutureWatcher<xieqian::storage::Health>::finished, &loop,
            &QEventLoop::quit);
    probe.start(kHealthCheckWaitMs);
    loop.exec();

    if (healthWatcher_->isFinished()) {
        finishHealthCheck(healthWatcher_->result());
        delete healthWatcher_;
        healthWatcher_ = nullptr;
        return;
    }

    // 超时：保持“加载中”状态，结果回来后补处理。finished 由 QFutureWatcher 在主线程派发。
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
        // 迁移失败时保留原库，不重建、不覆盖。
        stateLoaded_ = false;
        storageReady_ = false;
        emit storageReadyChanged();
        return;
    }

    // 加载阶段允许旧 data.json 迁移写库；迁移/读取任一失败都不放行存储。
    stateLoaded_ = true;
    if (!migrateLegacyJson()) {
        stateLoaded_ = false;
        storageReady_ = false;
        raiseStorageError(QStringLiteral("旧版 data.json 迁移失败，原数据库未被覆盖"));
        emit storageReadyChanged();
        return;
    }
    if (!readState(false)) {
        stateLoaded_ = false;
        storageReady_ = false;
        emit storageReadyChanged();
        return;
    }

    // 欢迎弹窗可能在状态加载完成前触发 markFirstRunSeen()：加载后补上，避免被配置重读覆盖。
    if (pendingFirstRunSeen_) {
        pendingFirstRunSeen_ = false;
        firstRunSeen_ = true;
        dirty_ = true;
    }

    storageReady_ = true;
    emit storageReadyChanged();
    emit rosterUpdated();
    emit historyUpdated();
    emit customWheelsChanged();
    emit drawSettingsChanged();
    emit soundEnabledChanged();
    emit motionEnabledChanged();
    emit genshinStateChanged();
    emit genshinHistoryChanged();
    emit genshinSettingsChanged();

    // 补做加载前被推迟的写入（首次启动标记、加载期间修改的偏好）；绝不以空内存覆盖数据库。
    if (deferredSave_ || dirty_) {
        if (wheelSpinning_) {
            deferredSave_ = true;
        } else {
            deferredSave_ = false;
            if (saveTimer_ != nullptr) {
                saveTimer_->stop();
            }
            (void)writeState();
        }
    }
}

bool BackendBridge::recoverFromCorruption(const QString &reason)
{
    const QString path = dataFilePath();
    stateLoaded_ = false;
    if (path.isEmpty()) {
        storageReady_ = false;
        emit storageReadyChanged();
        return false;
    }

    // 先把 WAL 合并回主库，再关闭连接，否则改名后 --wal 会残留。
    if (database_.isValid() && database_.isOpen()) {
        QSqlQuery checkpoint(database_);
        checkpoint.exec(QStringLiteral("PRAGMA wal_checkpoint(TRUNCATE)"));
    }
    closeDatabase();

    // 除带时间戳的隔离文件外，再留一份固定名 data.db.bak 便于人工取证。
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

    // data.db 重建为空库；config.json 独立保存，设置与自定义转盘仍可恢复。
    roster_->clear();
    invalidateRosterIndex();
    history_.clear();
    genshinPity_ = xieqian::core::GenshinPityState{};
    genshinHistory_.clear();
    genshinHistoryRewritePending_ = false;
    drawEngine_->clearDrawnHistory();
    historyRewritePending_ = false;
    roundStateRewritePending_ = false;
    const bool pendingFirstRun = pendingFirstRunSeen_;
    pendingFirstRunSeen_ = false;
    // 构造时已预读 config 的恢复路径保留加载窗口内的偏好改动；只有 openDatabase 失败的
    // 极端路径尚未预读，才从 config.json 重新加载。
    if (!configPreloaded_) {
        (void)loadConfig();
    }
    if (pendingFirstRun) {
        firstRunSeen_ = true;
    }

    qWarning().noquote() << "[DB] recovered | oldFile=" << isolation.target << "| reason=" << reason;
    recoveredDatabasePath_ = isolation.target;
    stateLoaded_ = true;
    storageReady_ = true;
    emit storageReadyChanged();
    emit storageRecovered(isolation.target);
    emit rosterUpdated();
    emit historyUpdated();
    emit customWheelsChanged();
    emit drawSettingsChanged();
    emit soundEnabledChanged();
    emit motionEnabledChanged();
    emit genshinStateChanged();
    emit genshinHistoryChanged();
    emit genshinSettingsChanged();
    if (pendingFirstRun || dirty_ || deferredSave_) {
        deferredSave_ = false;
        saveState();
    }
    return true;
}

bool BackendBridge::ensureWritableDataDirectory()
{
    QStringList candidates;
    // 自动化测试/便携场景可显式指定数据目录；优先级高于注册表与系统默认位置。
    const QString overrideDir = qEnvironmentVariable("XIEQIAN_DATA_DIR").trimmed();
    if (!overrideDir.isEmpty()) {
        candidates << overrideDir;
    }
    // 安装器可选写入 HKCU\Software\XieQian\DataPath；仍优先尊重它，但不再提示/依赖防还原脚本。
    QSettings settings(QStringLiteral("HKEY_CURRENT_USER\\Software\\XieQian"), QSettings::NativeFormat);
    const QString custom = settings.value(QStringLiteral("DataPath")).toString().trimmed();
    if (!custom.isEmpty()) {
        candidates << custom;
    }
    candidates << QStandardPaths::writableLocation(QStandardPaths::AppDataLocation)
               << QStandardPaths::writableLocation(QStandardPaths::HomeLocation)
               << QStandardPaths::writableLocation(QStandardPaths::TempLocation);
    candidates.removeDuplicates();

    for (const QString &candidate : candidates) {
        if (candidate.isEmpty()) {
            continue;
        }
        if (!QDir().mkpath(candidate)) {
            qWarning().noquote() << "[DB] path rejected | dir=" << candidate << "| reason=mkpath_failed";
            continue;
        }

        // 用临时文件探写，避免只靠权限位误判（还原卡/只读目录常见）。
        QTemporaryFile probe(QDir(candidate).filePath(QStringLiteral("xq_probe_XXXXXX")));
        if (!probe.open()) {
            qWarning().noquote() << "[DB] path rejected | dir=" << candidate << "| reason=not_writable";
            continue;
        }
        probe.close();

        dataDirectory_ = candidate;
        qInfo().noquote() << "[DB] data directory | path=" << dataDirectory_;
        emit databasePathChanged();
        return true;
    }

    return false;
}

QString BackendBridge::databasePath() const
{
    if (dataDirectory_.isEmpty()) {
        return QString();
    }
    return QDir(dataDirectory_).filePath(QStringLiteral("data.db"));
}

QString BackendBridge::recoveredDatabasePath() const
{
    return recoveredDatabasePath_;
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

QString BackendBridge::configFilePath() const
{
    if (dataDirectory_.isEmpty()) {
        return QString();
    }
    return QDir(dataDirectory_).filePath(QStringLiteral("config.json"));
}

// ─────────────────────────────────────────────────────────────
// 配置（config.json）与旧 Config 表迁移
// ─────────────────────────────────────────────────────────────

void BackendBridge::applyConfigDefaults()
{
    soundEnabled_ = true;
    motionEnabled_ = true;
    drawCount_ = 1;
    drawStrategy_ = xieqian::core::DrawStrategyKind::Random;
    activeWheelName_.clear();
    lastSelectedWheel_.clear();
    customWheels_.clear();
    firstRunSeen_ = false;
    genshinModeEnabled_ = true;
    capturingRadianceEnabled_ = true;
    genshinDemoRadiance_ = false;
    genshinQuality_ = 0;
    genshinFullTenPull_ = false;
}

bool BackendBridge::applyConfigObject(const QJsonObject &root, bool allowLegacyKeys)
{
    Q_UNUSED(allowLegacyKeys);

    const QJsonObject config = root.value(QStringLiteral("config")).isObject()
                                   ? root.value(QStringLiteral("config")).toObject()
                                   : root;

    soundEnabled_ = config.value(QStringLiteral("soundEnabled")).toBool(true);
    motionEnabled_ = config.value(QStringLiteral("motionEnabled")).toBool(true);
    drawCount_ = std::clamp(config.value(QStringLiteral("drawCount")).toInt(1),
                            kMinDrawCount, kMaxDrawCount);
    const int rawStrategy = config.value(QStringLiteral("drawStrategy")).toInt(0);
    drawStrategy_ = static_cast<xieqian::core::DrawStrategyKind>(std::clamp(rawStrategy, 0, 2));
    activeWheelName_ = config.value(QStringLiteral("activeWheel")).toString().trimmed();
    lastSelectedWheel_ = config.value(QStringLiteral("lastSelectedWheel")).toString().trimmed();
    firstRunSeen_ = config.value(QStringLiteral("firstRunSeen")).toBool(false);
    // 祈愿设置：旧 config.json（v1.2.8 及以前）没有这些键时使用默认值。
    genshinModeEnabled_ = config.value(QStringLiteral("genshinModeEnabled")).toBool(true);
    capturingRadianceEnabled_ =
        config.value(QStringLiteral("capturingRadianceEnabled")).toBool(true);
    genshinDemoRadiance_ = config.value(QStringLiteral("genshinDemoRadiance")).toBool(false);
    genshinQuality_ = std::clamp(config.value(QStringLiteral("genshinQuality")).toInt(0), 0, 3);
    genshinFullTenPull_ = config.value(QStringLiteral("genshinFullTenPull")).toBool(false);

    customWheels_.clear();
    const QJsonArray wheels = config.value(QStringLiteral("customWheels")).toArray();
    for (const QJsonValue &value : wheels) {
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

    const auto active = std::find_if(customWheels_.begin(), customWheels_.end(),
                                     [this](const CustomWheel &wheel) {
                                         return wheel.name == activeWheelName_;
                                     });
    if (active == customWheels_.end()) {
        activeWheelName_ = customWheels_.empty() ? QString() : customWheels_.back().name;
    }
    return true;
}

bool BackendBridge::readLegacyConfig(QHash<QString, QString> &config) const
{
    if (!database_.isValid() || !database_.isOpen()) {
        return false;
    }
    if (!tableExists(database_, QStringLiteral("config"))) {
        return false;
    }

    QSqlQuery query(database_);
    if (!query.exec(QStringLiteral("SELECT \"key\", \"value\" FROM config"))) {
        return false;
    }
    while (query.next()) {
        config.insert(query.value(0).toString(), query.value(1).toString());
    }
    return true;
}

bool BackendBridge::loadConfig()
{
    applyConfigDefaults();

    bool loaded = false;
    const QString path = configFilePath();
    if (!path.isEmpty()) {
        QFile file(path);
        if (file.exists() && file.open(QIODevice::ReadOnly)) {
            QJsonParseError parseError{};
            const QJsonDocument document = QJsonDocument::fromJson(file.readAll(), &parseError);
            file.close();
            if (parseError.error == QJsonParseError::NoError && document.isObject()) {
                loaded = applyConfigObject(document.object(), true);
            } else {
                qWarning().noquote() << "[CFG] invalid config.json |" << parseError.errorString();
            }
        }
    }

    if (!loaded) {
        // 首次升级：把旧 data.db 里的 Config 表读成 config.json；AI/动态权重键直接丢弃。
        QHash<QString, QString> legacy;
        if (readLegacyConfig(legacy) && !legacy.isEmpty()) {
            QJsonObject root;
            root.insert(QStringLiteral("soundEnabled"), configFlag(legacy, kCfgLegacySound, true));
            root.insert(QStringLiteral("motionEnabled"), configFlag(legacy, kCfgLegacyMotion, true));
            root.insert(QStringLiteral("drawCount"),
                        configText(legacy, kCfgLegacyDrawCount, QStringLiteral("1")).toInt());
            root.insert(QStringLiteral("drawStrategy"),
                        configText(legacy, kCfgLegacyDrawStrategy, QStringLiteral("0")).toInt());
            root.insert(QStringLiteral("activeWheel"),
                        configText(legacy, kCfgLegacyActiveWheel, QString()));
            root.insert(QStringLiteral("lastSelectedWheel"),
                        configText(legacy, kCfgLegacyLastWheel, QString()));
            root.insert(QStringLiteral("firstRunSeen"),
                        configFlag(legacy, kCfgLegacyFirstRunSeen, false));

            const QJsonDocument wheelsDocument = QJsonDocument::fromJson(
                configText(legacy, kCfgLegacyCustomWheels, QStringLiteral("[]")).toUtf8());
            root.insert(QStringLiteral("customWheels"), wheelsDocument.array());

            loaded = applyConfigObject(root, true);
            qInfo().noquote() << "[CFG] migrated legacy Config table → config.json | keys="
                              << legacy.size();
        }
    }

    if (!loaded) {
        applyConfigDefaults();
    }

    // 把迁移结果/默认值落成独立文件；失败只记录，不阻断离线使用。
    if (!path.isEmpty() && !saveConfig()) {
        qWarning().noquote() << "[CFG] unable to persist config.json | path=" << path;
    }
    return true;
}

QJsonObject BackendBridge::configToJson() const
{
    QJsonArray wheelArray;
    for (const CustomWheel &wheel : customWheels_) {
        QJsonObject entry;
        entry.insert(QStringLiteral("name"), wheel.name);
        entry.insert(QStringLiteral("options"), QJsonArray::fromStringList(wheel.options));
        wheelArray.append(entry);
    }

    QJsonObject root;
    root.insert(QStringLiteral("version"), kConfigVersion);
    root.insert(QStringLiteral("soundEnabled"), soundEnabled_);
    root.insert(QStringLiteral("motionEnabled"), motionEnabled_);
    root.insert(QStringLiteral("drawCount"), drawCount_);
    root.insert(QStringLiteral("drawStrategy"), static_cast<int>(drawStrategy_));
    root.insert(QStringLiteral("activeWheel"), activeWheelName_);
    root.insert(QStringLiteral("lastSelectedWheel"), lastSelectedWheel_);
    root.insert(QStringLiteral("customWheels"), wheelArray);
    root.insert(QStringLiteral("firstRunSeen"), firstRunSeen_);
    root.insert(QStringLiteral("genshinModeEnabled"), genshinModeEnabled_);
    root.insert(QStringLiteral("capturingRadianceEnabled"), capturingRadianceEnabled_);
    root.insert(QStringLiteral("genshinDemoRadiance"), genshinDemoRadiance_);
    root.insert(QStringLiteral("genshinQuality"), genshinQuality_);
    root.insert(QStringLiteral("genshinFullTenPull"), genshinFullTenPull_);
    return root;
}

bool BackendBridge::saveConfig()
{
    const QString path = configFilePath();
    if (path.isEmpty()) {
        return false;
    }
    QDir().mkpath(QFileInfo(path).absolutePath());

    QSaveFile file(path);
    if (!file.open(QIODevice::WriteOnly)) {
        qWarning().noquote() << "[CFG] open failed | path=" << path;
        return false;
    }
    const QByteArray payload = QJsonDocument(configToJson()).toJson(QJsonDocument::Indented);
    if (file.write(payload) != payload.size()) {
        file.cancelWriting();
        qWarning().noquote() << "[CFG] write failed | path=" << path;
        return false;
    }
    if (!file.commit()) {
        qWarning().noquote() << "[CFG] commit failed | path=" << path;
        return false;
    }
    return true;
}

bool BackendBridge::readState(bool reloadConfig)
{
    if (!storageReady_) {
        return false;
    }

    roster_->clear();
    invalidateRosterIndex();
    {
        QSqlQuery query(database_);
        if (!query.exec(QStringLiteral(
                "SELECT name, student_id, group_name, enabled, weight_milli "
                "FROM roster ORDER BY position ASC, id ASC"))) {
            raiseStorageError(QStringLiteral("读取名单失败：%1").arg(query.lastError().text()));
            return false;
        }
        while (query.next()) {
            xieqian::core::Participant participant;
            participant.name = query.value(0).toString().toStdString();
            participant.studentId = query.value(1).toString().toStdString();
            participant.group = query.value(2).toString().toStdString();
            participant.enabled = query.value(3).toInt() != 0;
            participant.weight = clampMilli(query.value(4).toLongLong());
            if (!participant.name.empty()) {
                roster_->add(std::move(participant));
            }
        }
    }

    history_.clear();
    historyRewritePending_ = false;
    roundStateRewritePending_ = false;
    {
        QSqlQuery query(database_);
        if (!query.exec(QString::fromLatin1(kHistorySelect))) {
            raiseStorageError(QStringLiteral("读取历史失败：%1").arg(query.lastError().text()));
            return false;
        }
        while (query.next()) {
            HistoryEntry entry;
            entry.name = query.value(0).toString();
            entry.time = query.value(1).toString();
            entry.drawBatch = query.value(2).toString();
            entry.pickIndex = query.value(3).toInt();
            entry.strategy = query.value(4).toInt();
            entry.randomValue = query.value(5).toLongLong();
            entry.totalWeight = query.value(6).toLongLong();
            entry.pickedWeight = query.value(7).toLongLong();
            entry.weightSnapshot = query.value(8).toString();
            entry.poolSize = query.value(9).toInt();
            entry.poolDigest = query.value(10).toString();
            entry.fallback = query.value(11).toInt() != 0;
            if (!entry.name.isEmpty()) {
                history_.push_back(std::move(entry));
            }
        }
    }
    trimHistoryToRetention();

    QStringList drawnIds;
    {
        QSqlQuery query(database_);
        if (query.exec(QStringLiteral("SELECT participant_key FROM round_state"))) {
            while (query.next()) {
                const QString id = query.value(0).toString();
                if (!id.isEmpty()) {
                    drawnIds.append(id);
                }
            }
        }
    }
    std::vector<std::string> drawnHistory;
    drawnHistory.reserve(static_cast<std::size_t>(drawnIds.size()));
    for (const QString &id : drawnIds) {
        drawnHistory.push_back(id.toStdString());
    }
    drawEngine_->setDrawnHistory(drawnHistory);

    // ── 祈愿保底状态与最近 1000 条记录（独立于转盘 history / round_state）──
    genshinPity_ = xieqian::core::GenshinPityState{};
    genshinHistory_.clear();
    genshinHistoryRewritePending_ = false;
    {
        QSqlQuery query(database_);
        if (!query.exec(QStringLiteral(
                "SELECT pity5, pity4, guaranteed_up, radiance_counter, total_pulls "
                "FROM genshin_pity WHERE id = 1"))) {
            raiseStorageError(QStringLiteral("读取祈愿保底失败：%1").arg(query.lastError().text()));
            return false;
        }
        if (query.next()) {
            xieqian::core::GenshinPityState loaded;
            loaded.pity5 = query.value(0).toInt();
            loaded.pity4 = query.value(1).toInt();
            loaded.guaranteedUP = query.value(2).toInt() != 0;
            loaded.radianceCounter = query.value(3).toInt();
            loaded.totalPulls = query.value(4).toInt();
            loaded.normalize();
            genshinPity_ = loaded;
        }
        // 没有行时保持默认（fresh 状态），首次祈愿后写入。
    }
    {
        QSqlQuery query(database_);
        if (!query.exec(QStringLiteral(
                "SELECT created_at, name, rarity, is_featured, is_capturing_radiance, "
                "pity5, pity4 FROM genshin_history ORDER BY id DESC LIMIT %1")
                            .arg(kGenshinHistoryRetentionLimit))) {
            raiseStorageError(QStringLiteral("读取祈愿记录失败：%1").arg(query.lastError().text()));
            return false;
        }
        while (query.next()) {
            GenshinHistoryEntry entry;
            entry.time = query.value(0).toString();
            entry.name = query.value(1).toString();
            const int rarity = query.value(2).toInt();
            entry.rarity = (rarity == 4 || rarity == 5) ? rarity : 3;
            entry.isFeatured = query.value(3).toInt() != 0;
            entry.isCapturingRadiance = query.value(4).toInt() != 0;
            entry.pity5 = std::clamp(query.value(5).toInt(), 0, 90);
            entry.pity4 = std::clamp(query.value(6).toInt(), 0, 10);
            if (!entry.name.isEmpty()) {
                genshinHistory_.push_back(std::move(entry));
            }
        }
        // 查询按 id 倒序取最近 1000 条，翻回时间正序（旧 → 新），与内存追加顺序一致。
        std::reverse(genshinHistory_.begin(), genshinHistory_.end());
    }

    // 配置在 SQLite 之外；构造时已预读，启动路径传 false 以免覆盖加载期间的用户改动。
    if (reloadConfig) {
        (void)loadConfig();
    }
    lastError_.clear();
    return true;
}

bool BackendBridge::writeState()
{
    // 首次加载完成前，内存里的名单/历史/祈愿/配置都是空默认值：绝不允许回写数据库。
    if (!stateLoaded_) {
        deferredSave_ = true;
        return false;
    }
    if (!storageReady_ || !database_.isOpen()) {
        return false;
    }

    const bool rewriteHistory = historyRewritePending_;
    const bool rewriteRound = roundStateRewritePending_;
    const bool rewriteGenshin = genshinHistoryRewritePending_;
    QString failure;

    bool ok = false;
    {
        TransactionFlag transactionFlag(transactionActive_);
        ok = xieqian::storage::runInTransaction(
            database_,
            [this, rewriteHistory, rewriteRound, rewriteGenshin, &failure]() -> bool {
            QSqlQuery query(database_);

            // 名单全量重写：人数少、顺序敏感，一次性覆盖最不容易产生半截状态。
            if (!query.exec(QStringLiteral("DELETE FROM roster"))) {
                failure = query.lastError().text();
                return false;
            }
            if (!query.prepare(QStringLiteral(
                    "INSERT INTO roster(name, student_id, group_name, enabled, weight_milli, position) "
                    "VALUES(?, ?, ?, ?, ?, ?)"))) {
                failure = query.lastError().text();
                return false;
            }
            for (std::size_t index = 0; index < roster_->size(); ++index) {
                const xieqian::core::Participant &participant = roster_->at(index);
                query.bindValue(0, QString::fromStdString(participant.name));
                query.bindValue(1, QString::fromStdString(participant.studentId));
                query.bindValue(2, QString::fromStdString(participant.group));
                query.bindValue(3, participant.enabled ? 1 : 0);
                query.bindValue(4, static_cast<qlonglong>(participant.weight));
                query.bindValue(5, static_cast<int>(index));
                if (!query.exec()) {
                    failure = query.lastError().text();
                    return false;
                }
            }

            if (rewriteHistory) {
                if (!query.exec(QStringLiteral("DELETE FROM history"))) {
                    failure = query.lastError().text();
                    return false;
                }
                QVector<HistoryEntry> entries;
                entries.reserve(static_cast<qsizetype>(history_.size()));
                for (const HistoryEntry &entry : history_) {
                    entries.push_back(entry);
                }
                if (!insertHistoryRows(entries, failure)) {
                    return false;
                }
            }

            if (rewriteRound) {
                if (!query.exec(QStringLiteral("DELETE FROM round_state"))) {
                    failure = query.lastError().text();
                    return false;
                }
                const std::vector<std::string> drawn = drawEngine_->drawnHistory();
                QStringList ids;
                ids.reserve(static_cast<qsizetype>(drawn.size()));
                for (const std::string &id : drawn) {
                    ids.append(QString::fromStdString(id));
                }
                if (!insertRoundStateRows(ids, failure)) {
                    return false;
                }
            }

            // 祈愿保底始终从内存回写：避免设置/名单等其它保存路径把保底覆盖成旧值。
            if (!upsertGenshinPityRow(genshinPity_, failure)) {
                return false;
            }
            // 祈愿记录只有清空/导入/旧 JSON 迁移后才需要整表重写；普通祈愿在自身事务内追加。
            if (rewriteGenshin) {
                QSqlQuery clearHistory(database_);
                if (!clearHistory.exec(QStringLiteral("DELETE FROM genshin_history"))) {
                    failure = clearHistory.lastError().text();
                    return false;
                }
                QVector<GenshinHistoryEntry> entries;
                entries.reserve(static_cast<qsizetype>(genshinHistory_.size()));
                for (const GenshinHistoryEntry &entry : genshinHistory_) {
                    entries.push_back(entry);
                }
                if (!insertGenshinHistoryRows(entries, failure)) {
                    return false;
                }
            }
            return true;
            },
            &failure);
    }

    if (!ok) {
        raiseStorageError(QStringLiteral("保存数据失败：%1").arg(failure));
        emit storageWriteFailed(storageError_);
        return false;
    }

    historyRewritePending_ = false;
    roundStateRewritePending_ = false;
    genshinHistoryRewritePending_ = false;
    dirty_ = false;
    deferredSave_ = false;
    noteWriteCommitted();

    if (!saveConfig()) {
        raiseStorageError(QStringLiteral("设置保存失败：无法写入 config.json"));
        emit storageWriteFailed(storageError_);
        return false;
    }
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
    // 写冻结：动画期间不启动 debounce 计时器，改动挂到 deferredSave_，由 setWheelSpinning(false) 补做。
    // 首次加载完成前同样只记录，由 finishHealthCheck 加载真实状态后再补写。
    if (!stateLoaded_ || wheelSpinning_) {
        deferredSave_ = true;
        if (saveTimer_ != nullptr) {
            saveTimer_->stop();
        }
        return;
    }
    if (saveTimer_ != nullptr) {
        saveTimer_->start();
    } else {
        (void)writeState();
    }
}

void BackendBridge::flushState()
{
    // 强制落盘（抽奖/祈愿事务前、退出、导入前）：忽略写冻结，保证退出前不丢数据。
    if (!stateLoaded_) {
        return;  // 尚未加载真实状态时退出：保留磁盘原状，不能用空内存覆盖。
    }
    if (saveTimer_ != nullptr) {
        saveTimer_->stop();
    }
    if (dirty_) {
        (void)writeState();
    }
}

// ─────────────────────────────────────────────────────────────
// 流畅性：写冻结 / 分级 WAL checkpoint / 内存监控
// ─────────────────────────────────────────────────────────────

void BackendBridge::setWheelSpinning(bool spinning)
{
    if (wheelSpinning_ == spinning) {
        return;
    }
    wheelSpinning_ = spinning;

    if (spinning) {
        // 动画开始：冻结 debounce 落盘与 WAL checkpoint，已排队的改动转入 deferredSave_。
        if (saveTimer_ != nullptr && saveTimer_->isActive()) {
            saveTimer_->stop();
        }
        if (dirty_) {
            deferredSave_ = true;
        }
        if (maintenanceScheduled_ || maintenancePending_) {
            maintenancePending_ = true;
        }
        return;
    }

    // 动画结束：立即补做被推迟的落盘（配置/名单等），再排队 checkpoint。
    if (stateLoaded_ && (deferredSave_ || dirty_)) {
        deferredSave_ = false;
        if (saveTimer_ != nullptr) {
            saveTimer_->stop();
        }
        if (!writeState()) {
            qWarning().noquote() << "[FREEZE] deferred save failed | reason=" << storageError_;
        }
    }
    if (stateLoaded_ && maintenancePending_) {
        scheduleStorageMaintenance();
    }
}

void BackendBridge::noteWriteCommitted()
{
    ++writeTransactionCount_;
    if (writeTransactionCount_ % kCheckpointEveryWrites == 0) {
        scheduleStorageMaintenance();
    }
}

void BackendBridge::scheduleStorageMaintenance()
{
    if (maintenanceScheduled_) {
        return;
    }
    maintenanceScheduled_ = true;
    // 空闲排队：让当前事务/信号处理先完成，再在事件循环中执行 checkpoint。
    QTimer::singleShot(0, this, [this]() {
        maintenanceScheduled_ = false;
        (void)runStorageMaintenance();
    });
}

bool BackendBridge::runStorageMaintenance()
{
    if (!stateLoaded_ || !storageReady_ || !database_.isValid() || !database_.isOpen()) {
        return false;
    }
    // 动画期间与事务内一律不 checkpoint：只记 pending，等 setWheelSpinning(false) / 事务结束后补做。
    if (wheelSpinning_ || transactionActive_) {
        maintenancePending_ = true;
        return false;
    }
    if (storageMaintenanceBusy_) {
        return false;
    }

    storageMaintenanceBusy_ = true;
    emit storageMaintenanceChanged();

    const QString path = dataFilePath();
    const qint64 before = xieqian::storage::walSizeBytes(path);
    const QString firstMode =
        before > kWalCheckpointThresholdBytes ? QStringLiteral("FULL") : QStringLiteral("PASSIVE");

    const xieqian::storage::CheckpointResult first =
        xieqian::storage::walCheckpoint(database_, firstMode);
    qint64 after = xieqian::storage::walSizeBytes(path);
    bool ok = first.ok;
    if (first.ok) {
        qInfo().noquote() << "[WAL] checkpoint | mode=" << firstMode << "| before=" << before
                          << "| after=" << after << "| busy=" << first.busy
                          << "| log=" << first.logFrames
                          << "| checkpointed=" << first.checkpointedFrames;
    } else {
        qWarning().noquote() << "[WAL] checkpoint failed | mode=" << firstMode
                             << "| before=" << before << "| error=" << first.error;
    }

    // 若 checkpoint 后 WAL 仍超过阈值（或 FULL 未截断文件），升级为 TRUNCATE 强制回收。
    if (ok && after > kWalCheckpointThresholdBytes) {
        const xieqian::storage::CheckpointResult second =
            xieqian::storage::walCheckpoint(database_, QStringLiteral("TRUNCATE"));
        after = xieqian::storage::walSizeBytes(path);
        if (second.ok) {
            qInfo().noquote() << "[WAL] truncate | before=" << before << "| after=" << after
                              << "| busy=" << second.busy << "| log=" << second.logFrames
                              << "| checkpointed=" << second.checkpointedFrames;
        } else {
            qWarning().noquote() << "[WAL] truncate failed | error=" << second.error;
        }
    }

    if (ok) {
        lastObservedWalBytes_ = after;
        maintenancePending_ = false;
    }

    storageMaintenanceBusy_ = false;
    emit storageMaintenanceChanged();
    return ok;
}

qint64 BackendBridge::walSizeBytes() const
{
    if (dataDirectory_.isEmpty()) {
        return 0;
    }
    return xieqian::storage::walSizeBytes(
        QDir(dataDirectory_).filePath(QStringLiteral("data.db")));
}

void BackendBridge::refreshMemoryUsage()
{
    const int rssMb = readProcessRssMb();
    if (rssMb != processMemoryMb_) {
        processMemoryMb_ = rssMb;
        emit memoryUpdated();
    }
    if (rssMb <= 0) {
        return;  // 不支持的平台不做阈值告警
    }
    if (rssMb > kMemoryPressureThresholdMb) {
        // 跨阈值去重：持续高于阈值只发一次，回落到 rearm 线以下才重新武装。
        if (!memoryPressureActive_) {
            memoryPressureActive_ = true;
            qWarning().noquote() << "[MEM] pressure | rssMb=" << rssMb
                                 << "| thresholdMb=" << kMemoryPressureThresholdMb;
            emit memoryPressure(rssMb);
        }
    } else if (rssMb < kMemoryPressureRearmMb) {
        memoryPressureActive_ = false;
    }
}

void BackendBridge::raiseStorageError(const QString &message)
{
    storageError_ = message;
    qWarning().noquote() << message;
}

// ─────────────────────────────────────────────────────────────
// 抽签：整数权重 + 系统熵源 + 单事务审计
// ─────────────────────────────────────────────────────────────

QString BackendBridge::makeBatchId() const
{
    return QUuid::createUuid().toString(QUuid::WithoutBraces);
}

QString BackendBridge::makePoolDigest(const std::vector<xieqian::core::Participant> &pool) const
{
    QCryptographicHash hash(QCryptographicHash::Sha256);
    for (const xieqian::core::Participant &participant : pool) {
        const QString line = QString::fromStdString(xieqian::core::participantId(participant))
                             + QLatin1Char('=')
                             + QString::number(static_cast<qlonglong>(participant.weight))
                             + QLatin1Char(';');
        hash.addData(line.toUtf8());
    }
    return QString::fromLatin1(hash.result().toHex());
}

QString BackendBridge::makeWeightSnapshot(
    const std::vector<xieqian::core::Participant> &pool) const
{
    if (pool.size() > static_cast<std::size_t>(kFullSnapshotLimit)) {
        return QString();
    }
    QJsonArray entries;
    for (const xieqian::core::Participant &participant : pool) {
        QJsonObject item;
        item.insert(QStringLiteral("id"),
                    QString::fromStdString(xieqian::core::participantId(participant)));
        item.insert(QStringLiteral("w"), static_cast<qint64>(participant.weight));
        entries.append(item);
    }
    return QString::fromUtf8(QJsonDocument(entries).toJson(QJsonDocument::Compact));
}

QVector<BackendBridge::HistoryEntry> BackendBridge::buildHistoryEntries(
    const std::vector<xieqian::core::Participant> &pool,
    const xieqian::core::DrawOutcome &outcome, bool includeSnapshot)
{
    QVector<HistoryEntry> entries;
    if (outcome.winners.empty()) {
        return entries;
    }

    const QString batch = makeBatchId();
    const QString time = normalizedTimestamp();
    const QString digest = makePoolDigest(pool);
    const QString snapshot = includeSnapshot ? makeWeightSnapshot(pool) : QString();

    entries.reserve(static_cast<qsizetype>(outcome.winners.size()));
    for (std::size_t index = 0; index < outcome.winners.size(); ++index) {
        HistoryEntry entry;
        entry.name = QString::fromStdString(outcome.winners[index].name);
        entry.time = time;
        entry.drawBatch = batch;
        entry.pickIndex = static_cast<int>(index);
        entry.strategy = static_cast<int>(outcome.strategy);
        entry.poolSize = static_cast<int>(pool.size());
        entry.poolDigest = digest;
        entry.weightSnapshot = index == 0 ? snapshot : QString();
        if (index < outcome.picks.size()) {
            const xieqian::core::DrawPick &pick = outcome.picks[index];
            entry.randomValue = static_cast<qint64>(pick.randomValue);
            entry.totalWeight = static_cast<qint64>(pick.totalWeight);
            entry.pickedWeight = static_cast<qint64>(pick.pickedWeight);
            entry.fallback = pick.fallback;
        }
        entries.push_back(std::move(entry));
    }
    return entries;
}

bool BackendBridge::insertHistoryRows(const QVector<HistoryEntry> &entries, QString &error)
{
    if (entries.isEmpty()) {
        return true;
    }
    // QSqlQuery 把 null QString 绑定为 SQL NULL；历史表的文本列均为 NOT NULL，
    // 这里统一转成“空字符串”避免同批非首条（快照为空）触发约束失败。
    const auto textOrEmpty = [](const QString &value) {
        return value.isNull() ? QStringLiteral("") : value;
    };
    QSqlQuery query(database_);
    if (!query.prepare(QStringLiteral(
            "INSERT INTO history(name, created_at, draw_batch, pick_index, strategy, "
            "random_value, total_weight, picked_weight, weight_snapshot, pool_size, "
            "pool_digest, fallback) VALUES(?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)"))) {
        error = query.lastError().text();
        return false;
    }
    for (const HistoryEntry &entry : entries) {
        query.bindValue(0, textOrEmpty(entry.name));
        query.bindValue(1, textOrEmpty(entry.time));
        query.bindValue(2, textOrEmpty(entry.drawBatch));
        query.bindValue(3, entry.pickIndex);
        query.bindValue(4, entry.strategy);
        query.bindValue(5, QVariant::fromValue(static_cast<qlonglong>(entry.randomValue)));
        query.bindValue(6, QVariant::fromValue(static_cast<qlonglong>(entry.totalWeight)));
        query.bindValue(7, QVariant::fromValue(static_cast<qlonglong>(entry.pickedWeight)));
        query.bindValue(8, textOrEmpty(entry.weightSnapshot));
        query.bindValue(9, entry.poolSize);
        query.bindValue(10, textOrEmpty(entry.poolDigest));
        query.bindValue(11, entry.fallback ? 1 : 0);
        if (!query.exec()) {
            error = query.lastError().text();
            return false;
        }
    }
    return true;
}

bool BackendBridge::insertRoundStateRows(const QStringList &ids, QString &error)
{
    if (ids.isEmpty()) {
        return true;
    }
    QSqlQuery query(database_);
    if (!query.prepare(QStringLiteral(
            "INSERT OR IGNORE INTO round_state(participant_key) VALUES(?)"))) {
        error = query.lastError().text();
        return false;
    }
    for (const QString &id : ids) {
        query.bindValue(0, id);
        if (!query.exec()) {
            error = query.lastError().text();
            return false;
        }
    }
    return true;
}

bool BackendBridge::pruneHistoryRows(QString &error)
{
    QSqlQuery query(database_);
    if (!query.exec(QStringLiteral(
            "DELETE FROM history WHERE id NOT IN (SELECT id FROM history ORDER BY id DESC LIMIT %1)")
                        .arg(kHistoryRetentionLimit))) {
        error = query.lastError().text();
        return false;
    }
    return true;
}

void BackendBridge::trimHistoryMemory()
{
    if (history_.size() <= static_cast<std::size_t>(kHistoryRetentionLimit)) {
        return;
    }
    const std::size_t excess = history_.size() - static_cast<std::size_t>(kHistoryRetentionLimit);
    history_.erase(history_.begin(),
                   history_.begin() + static_cast<std::ptrdiff_t>(excess));
}

void BackendBridge::trimHistoryToRetention()
{
    if (history_.size() <= static_cast<std::size_t>(kHistoryRetentionLimit)) {
        return;
    }
    if (storageReady_ && database_.isOpen()) {
        QString error;
        if (!pruneHistoryRows(error)) {
            qWarning().noquote() << "[HISTORY] prune failed |" << error;
        }
    }
    trimHistoryMemory();
}

QVariantList BackendBridge::performRosterDraw(int requestedCount, bool single)
{
    QVariantList result;
    if (!stateLoaded_) {
        lastError_ = QStringLiteral("数据正在加载，请稍候再试");
        return result;
    }
    const std::vector<xieqian::core::Participant> pool = roster_->enabledParticipants();
    if (pool.empty()) {
        return result;
    }
    const int wanted = std::clamp(requestedCount, kMinDrawCount, kMaxDrawCount);

    // 抽奖前先把待落盘的名单/设置刷到磁盘，保证“抽奖事务”读到的权重与界面一致。
    flushState();

    // 事务期间禁止 WAL checkpoint（runStorageMaintenance 会拒绝并记 pending）。
    TransactionFlag transactionFlag(transactionActive_);
    const bool canPersist = storageReady_ && database_.isOpen();
    const std::vector<std::string> previousDrawn = drawEngine_->drawnHistory();

    QString failure;
    if (canPersist && !xieqian::storage::beginImmediate(database_, &failure)) {
        raiseStorageError(QStringLiteral("开启抽奖事务失败：%1").arg(failure));
        emit storageWriteFailed(storageError_);
        return result;
    }

    const xieqian::core::DrawOutcome outcome = drawEngine_->draw(pool, wanted, drawStrategy_);
    if (outcome.winners.empty()) {
        if (canPersist) {
            xieqian::storage::rollback(database_);
        }
        return result;
    }

    const QVector<HistoryEntry> entries = buildHistoryEntries(pool, outcome, true);

    if (canPersist) {
        bool ok = insertHistoryRows(entries, failure);
        if (ok && drawStrategy_ == xieqian::core::DrawStrategyKind::NoRepeat) {
            QStringList roundIds;
            roundIds.reserve(static_cast<qsizetype>(outcome.winners.size()));
            for (const xieqian::core::Participant &winner : outcome.winners) {
                roundIds.append(QString::fromStdString(xieqian::core::participantId(winner)));
            }
            ok = insertRoundStateRows(roundIds, failure);
        }
        if (ok) {
            ok = pruneHistoryRows(failure);
        }
        if (ok) {
            ok = xieqian::storage::commit(database_, &failure);
        }
        if (!ok) {
            xieqian::storage::rollback(database_);
            // 事务失败：连同 NoRepeat 已抽集合一起回滚，避免“界面未中奖、内存已记中签”。
            drawEngine_->setDrawnHistory(previousDrawn);
            raiseStorageError(QStringLiteral("抽奖结果写入失败，已回滚：%1").arg(failure));
            emit storageWriteFailed(storageError_);
            return result;
        }
        qInfo().noquote() << "[DRAW] committed | strategy=" << static_cast<int>(outcome.strategy)
                          << "| winners=" << static_cast<int>(outcome.winners.size())
                          << "| pool=" << static_cast<int>(pool.size());
        noteWriteCommitted();
    } else {
        emit storageWriteFailed(QStringLiteral("数据存储不可用，本次抽奖结果只保留在内存中"));
    }

    for (const HistoryEntry &entry : entries) {
        history_.push_back(entry);
    }
    trimHistoryMemory();

    QStringList names;
    names.reserve(static_cast<qsizetype>(outcome.winners.size()));
    for (const xieqian::core::Participant &winner : outcome.winners) {
        names.append(QString::fromStdString(winner.name));
        result.append(QString::fromStdString(winner.name));
    }

    if (!names.isEmpty()) {
        emit historyUpdated();
        emit rosterUpdated();
        if (single) {
            emit winnerDrawn(names.first());
        } else {
            emit winnersDrawn(names);
        }
    }
    return result;
}

QString BackendBridge::drawWinner()
{
    const QVariantList names = performRosterDraw(1, true);
    return names.isEmpty() ? QString() : names.first().toString();
}

QVariantList BackendBridge::drawMultipleWinners()
{
    return performRosterDraw(drawCount_, false);
}

QString BackendBridge::performCustomWheelDraw(const QStringList &options)
{
    if (!stateLoaded_) {
        lastError_ = QStringLiteral("数据正在加载，请稍候再试");
        return QString();
    }
    QStringList cleaned;
    cleaned.reserve(options.size());
    for (const QString &raw : options) {
        const QString option = raw.trimmed();
        if (!option.isEmpty() && !cleaned.contains(option)) {
            cleaned.append(option);
        }
    }
    if (cleaned.isEmpty()) {
        return QString();
    }

    std::vector<xieqian::core::Participant> pool;
    pool.reserve(static_cast<std::size_t>(cleaned.size()));
    for (const QString &option : cleaned) {
        xieqian::core::Participant participant;
        participant.name = option.toStdString();
        participant.weight = xieqian::core::kWeightScale;
        pool.push_back(std::move(participant));
    }

    flushState();

    // 事务期间禁止 WAL checkpoint（runStorageMaintenance 会拒绝并记 pending）。
    TransactionFlag transactionFlag(transactionActive_);
    const bool canPersist = storageReady_ && database_.isOpen();
    QString failure;
    if (canPersist && !xieqian::storage::beginImmediate(database_, &failure)) {
        raiseStorageError(QStringLiteral("开启抽奖事务失败：%1").arg(failure));
        emit storageWriteFailed(storageError_);
        return QString();
    }

    const xieqian::core::DrawOutcome outcome =
        drawEngine_->draw(pool, 1, xieqian::core::DrawStrategyKind::Random);
    if (outcome.winners.empty()) {
        if (canPersist) {
            xieqian::storage::rollback(database_);
        }
        return QString();
    }

    const QVector<HistoryEntry> entries = buildHistoryEntries(pool, outcome, true);
    if (canPersist) {
        bool ok = insertHistoryRows(entries, failure);
        if (ok) {
            ok = pruneHistoryRows(failure);
        }
        if (ok) {
            ok = xieqian::storage::commit(database_, &failure);
        }
        if (!ok) {
            xieqian::storage::rollback(database_);
            raiseStorageError(QStringLiteral("抽奖结果写入失败，已回滚：%1").arg(failure));
            emit storageWriteFailed(storageError_);
            return QString();
        }
        noteWriteCommitted();
    } else {
        emit storageWriteFailed(QStringLiteral("数据存储不可用，本次抽奖结果只保留在内存中"));
    }

    for (const HistoryEntry &entry : entries) {
        history_.push_back(entry);
    }
    trimHistoryMemory();
    emit historyUpdated();
    return QString::fromStdString(outcome.winners.front().name);
}

QString BackendBridge::drawCustomOption(const QStringList &options)
{
    return performCustomWheelDraw(options);
}

void BackendBridge::updateDrawSettings(int count, int strategy)
{
    if (strategy < static_cast<int>(xieqian::core::DrawStrategyKind::Random) ||
        strategy > static_cast<int>(xieqian::core::DrawStrategyKind::Weighted)) {
        return;
    }

    const int nextCount = std::clamp(count, kMinDrawCount, kMaxDrawCount);
    const auto nextStrategy = static_cast<xieqian::core::DrawStrategyKind>(strategy);

    if (drawCount_ == nextCount && drawStrategy_ == nextStrategy) {
        return;
    }

    drawCount_ = nextCount;
    drawStrategy_ = nextStrategy;
    saveState();
    emit drawSettingsChanged();
}

double BackendBridge::effectiveWeight(const xieqian::core::Participant &participant) const
{
    // 加权：扇区宽度 = 静态权重（千分位 → 显示值）；防连抽：已中签 0，其余 1；等概率：1。
    if (drawStrategy_ == xieqian::core::DrawStrategyKind::Weighted) {
        return static_cast<double>(participant.weight) / static_cast<double>(xieqian::core::kWeightScale);
    }
    if (drawStrategy_ == xieqian::core::DrawStrategyKind::NoRepeat) {
        return drawEngine_->isDrawn(participant) ? 0.0 : 1.0;
    }
    return 1.0;
}

void BackendBridge::rebuildRosterIndex() const
{
    rosterIndexById_.clear();
    rosterIndexById_.reserve(static_cast<int>(roster_->size()));
    for (std::size_t index = 0; index < roster_->size(); ++index) {
        const QString id =
            QString::fromStdString(xieqian::core::participantId(roster_->at(index)));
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
        if (QString::fromStdString(xieqian::core::participantId(participant)) != id) {
            return nullptr;
        }
        return &participant;
    };

    if (const auto *participant = resolve()) {
        return effectiveWeight(*participant);
    }

    rebuildRosterIndex();
    if (const auto *participant = resolve()) {
        return effectiveWeight(*participant);
    }
    return 0.0;
}

QVariantMap BackendBridge::historyToVariant(const HistoryEntry &entry)
{
    QVariantMap record;
    record.insert(QStringLiteral("name"), entry.name);
    record.insert(QStringLiteral("time"), entry.time);
    return record;
}

QVariantList BackendBridge::getHistory()
{
    QVariantList history;
    for (auto entry = history_.rbegin(); entry != history_.rend(); ++entry) {
        history.append(historyToVariant(*entry));
    }
    return history;
}

void BackendBridge::requestHistory(const QString &requestId)
{
    // 主线程把历史拷贝成共享快照；工作线程只做 QVariant 转换，不触碰 QSqlDatabase / this。
    auto entries = std::make_shared<std::vector<HistoryEntry>>(history_);
    auto *watcher = new QFutureWatcher<QVariantList>(this);
    connect(watcher, &QFutureWatcher<QVariantList>::finished, this,
            [this, watcher, requestId]() {
                const QVariantList history = watcher->result();
                watcher->deleteLater();
                emit historyReady(requestId, history);
            });
    watcher->setFuture(QtConcurrent::run([entries]() {
        QVariantList history;
        history.reserve(static_cast<qsizetype>(entries->size()));
        for (auto entry = entries->rbegin(); entry != entries->rend(); ++entry) {
            history.append(BackendBridge::historyToVariant(*entry));
        }
        return history;
    }));
}

void BackendBridge::clearHistory()
{
    if (!stateLoaded_) {
        lastError_ = QStringLiteral("数据正在加载，请稍候再试");
        return;
    }
    if (history_.empty()) {
        return;
    }
    history_.clear();
    historyRewritePending_ = true;
    saveState();
    if (!wheelSpinning_) {
        flushState();  // 清空类操作立即落盘，避免 220ms 防抖窗口内退出导致“清空又回来”。
    }
    emit historyUpdated();
}

void BackendBridge::clearAllData()
{
    if (!stateLoaded_) {
        lastError_ = QStringLiteral("数据正在加载，请稍候再试");
        return;
    }
    // 只清除名单、历史与本轮防连抽状态；自定义转盘与偏好设置保留。
    roster_->clear();
    invalidateRosterIndex();
    history_.clear();
    drawEngine_->clearDrawnHistory();
    historyRewritePending_ = true;
    roundStateRewritePending_ = true;
    saveState();
    if (!wheelSpinning_) {
        flushState();
    }
    emit rosterUpdated();
    emit historyUpdated();
}

void BackendBridge::resetDrawStats()
{
    if (!stateLoaded_) {
        lastError_ = QStringLiteral("数据正在加载，请稍候再试");
        return;
    }
    drawEngine_->clearDrawnHistory();
    roundStateRewritePending_ = true;
    saveState();
    if (!wheelSpinning_) {
        flushState();
    }
    emit rosterUpdated();
}

// ─────────────────────────────────────────────────────────────
// 祈愿（原神式，独立于转盘 / 名单 / 历史）
// ─────────────────────────────────────────────────────────────

QVariantMap BackendBridge::genshinItemToVariant(const xieqian::core::GenshinItem &item)
{
    QVariantMap record;
    record.insert(QStringLiteral("name"), QString::fromStdString(item.name));
    record.insert(QStringLiteral("rarity"), static_cast<int>(item.rarity));
    record.insert(QStringLiteral("isFeatured"), item.isFeatured);
    record.insert(QStringLiteral("isCapturingRadiance"), item.isCapturingRadiance);
    return record;
}

QVariantMap BackendBridge::genshinHistoryToVariant(const GenshinHistoryEntry &entry)
{
    QVariantMap record;
    record.insert(QStringLiteral("name"), entry.name);
    record.insert(QStringLiteral("rarity"), entry.rarity);
    record.insert(QStringLiteral("isFeatured"), entry.isFeatured);
    record.insert(QStringLiteral("isCapturingRadiance"), entry.isCapturingRadiance);
    record.insert(QStringLiteral("time"), entry.time);
    return record;
}

QVariantList BackendBridge::buildGenshinHistoryList(int limit) const
{
    QVariantList list;
    const int total = static_cast<int>(genshinHistory_.size());
    const int count = limit > 0 ? std::min(limit, total) : total;
    list.reserve(count);
    // 内存按旧 → 新追加；对外倒序（最新一条在最前）。
    for (int offset = 0; offset < count; ++offset) {
        const std::size_t index =
            genshinHistory_.size() - 1 - static_cast<std::size_t>(offset);
        list.append(genshinHistoryToVariant(genshinHistory_[index]));
    }
    return list;
}

QVector<BackendBridge::GenshinHistoryEntry> BackendBridge::buildGenshinHistoryEntries(
    const xieqian::core::GenshinPityState &before,
    const xieqian::core::GenshinPullOutcome &outcome) const
{
    QVector<GenshinHistoryEntry> entries;
    entries.reserve(static_cast<qsizetype>(outcome.items.size()));
    // genshin_history.pity5 / pity4 记录「该抽发生时的累计垫抽数（含本次）」：
    // 由抽前状态与每抽稀有度重建，规则与 core 一致（5★ 双清零；4★ 清 pity4、pity5 继续累计；
    // 3★ 两者继续累计）。仅作审计，不参与任何概率计算。
    int pity5 = std::clamp(before.pity5, 0, 89);
    int pity4 = std::clamp(before.pity4, 0, 9);
    const QString time = normalizedTimestamp();
    for (const xieqian::core::GenshinItem &item : outcome.items) {
        GenshinHistoryEntry entry;
        entry.time = time;
        entry.name = QString::fromStdString(item.name);
        const int rarity = static_cast<int>(item.rarity);
        entry.rarity = (rarity == 4 || rarity == 5) ? rarity : 3;
        entry.isFeatured = item.isFeatured;
        entry.isCapturingRadiance = item.isCapturingRadiance;
        const int candidate5 = pity5 + 1;
        const int candidate4 = pity4 + 1;
        entry.pity5 = candidate5;
        entry.pity4 = candidate4;
        entries.push_back(entry);

        if (entry.rarity == 5) {
            pity5 = 0;
            pity4 = 0;
        } else if (entry.rarity == 4) {
            pity5 = candidate5;
            pity4 = 0;
        } else {
            pity5 = candidate5;
            pity4 = candidate4;
        }
    }
    return entries;
}

bool BackendBridge::upsertGenshinPityRow(const xieqian::core::GenshinPityState &state,
                                         QString &error)
{
    QSqlQuery query(database_);
    if (!query.prepare(QStringLiteral(
            "INSERT OR REPLACE INTO genshin_pity"
            "(id, pity5, pity4, guaranteed_up, radiance_counter, total_pulls, updated_at) "
            "VALUES(1, ?, ?, ?, ?, ?, ?)"))) {
        error = query.lastError().text();
        return false;
    }
    query.bindValue(0, state.pity5);
    query.bindValue(1, state.pity4);
    query.bindValue(2, state.guaranteedUP ? 1 : 0);
    query.bindValue(3, state.radianceCounter);
    query.bindValue(4, state.totalPulls);
    query.bindValue(5, normalizedTimestamp());
    if (!query.exec()) {
        error = query.lastError().text();
        return false;
    }
    return true;
}

bool BackendBridge::insertGenshinHistoryRows(const QVector<GenshinHistoryEntry> &entries,
                                             QString &error)
{
    if (entries.isEmpty()) {
        return true;
    }
    QSqlQuery query(database_);
    if (!query.prepare(QStringLiteral(
            "INSERT INTO genshin_history"
            "(created_at, name, rarity, is_featured, is_capturing_radiance, pity5, pity4) "
            "VALUES(?, ?, ?, ?, ?, ?, ?)"))) {
        error = query.lastError().text();
        return false;
    }
    for (const GenshinHistoryEntry &entry : entries) {
        query.bindValue(0, entry.time.isNull() ? QStringLiteral("") : entry.time);
        query.bindValue(1, entry.name.isNull() ? QStringLiteral("") : entry.name);
        query.bindValue(2, entry.rarity);
        query.bindValue(3, entry.isFeatured ? 1 : 0);
        query.bindValue(4, entry.isCapturingRadiance ? 1 : 0);
        query.bindValue(5, entry.pity5);
        query.bindValue(6, entry.pity4);
        if (!query.exec()) {
            error = query.lastError().text();
            return false;
        }
    }
    return true;
}

bool BackendBridge::pruneGenshinHistoryRows(QString &error)
{
    QSqlQuery query(database_);
    if (!query.exec(QStringLiteral(
            "DELETE FROM genshin_history WHERE id NOT IN "
            "(SELECT id FROM genshin_history ORDER BY id DESC LIMIT %1)")
                        .arg(kGenshinHistoryRetentionLimit))) {
        error = query.lastError().text();
        return false;
    }
    return true;
}

void BackendBridge::trimGenshinHistoryMemory()
{
    if (genshinHistory_.size() <= static_cast<std::size_t>(kGenshinHistoryRetentionLimit)) {
        return;
    }
    const std::size_t excess =
        genshinHistory_.size() - static_cast<std::size_t>(kGenshinHistoryRetentionLimit);
    genshinHistory_.erase(genshinHistory_.begin(),
                          genshinHistory_.begin() + static_cast<std::ptrdiff_t>(excess));
}

QVariantList BackendBridge::performGenshinPull(int requestedCount)
{
    const int count = std::clamp(requestedCount, 1, 10);
    lastError_.clear();
    if (!stateLoaded_) {
        lastError_ = QStringLiteral("数据正在加载，请稍候再试");
        return {};
    }

    // 先快照内存状态；在 nextState 上抽取，只有成功（落库或内存模式）才写回 genshinPity_。
    const xieqian::core::GenshinPityState previousState = genshinPity_;
    xieqian::core::GenshinPityState nextState = previousState;
    xieqian::core::GenshinGachaConfig config;
    config.capturingRadianceEnabled = capturingRadianceEnabled_;
    // 演示开关只作用于本次 pull：单抽整抽强制明光；十连仅第一抽（由 core 处理）。
    const bool demoRequested = genshinDemoRadiance_;
    config.demoForceRadiance = demoRequested;

    const xieqian::core::GenshinPullOutcome outcome =
        genshinGacha_->pullMany(nextState, count, *genshinRandom_, config);
    if (outcome.items.empty()) {
        return {};
    }
    nextState.normalize();
    const QVector<GenshinHistoryEntry> entries =
        buildGenshinHistoryEntries(previousState, outcome);

    const bool canPersist = storageReady_ && database_.isValid() && database_.isOpen();
    if (canPersist) {
        QString failure;
        bool ok = false;
        {
            TransactionFlag transactionFlag(transactionActive_);
            ok = xieqian::storage::runInTransaction(
                database_,
                [this, &nextState, &entries, &failure]() -> bool {
                    if (!upsertGenshinPityRow(nextState, failure)) {
                        return false;
                    }
                    if (!insertGenshinHistoryRows(entries, failure)) {
                        return false;
                    }
                    if (!pruneGenshinHistoryRows(failure)) {
                        return false;
                    }
                    return true;
                },
                &failure);
        }
        if (!ok) {
            // 事务失败：回滚内存状态（不推进保底、不追加记录），保留 genshinDemoRadiance 原值。
            genshinPity_ = previousState;
            raiseStorageError(QStringLiteral("祈愿结果写入失败，已回滚：%1").arg(failure));
            lastError_ = storageError_;
            emit storageWriteFailed(storageError_);
            return {};
        }
        noteWriteCommitted();
    }

    // 成功：写回内存状态并追加记录（内存模式下同样保留，只是不落库）。
    genshinPity_ = nextState;
    genshinHistory_.insert(genshinHistory_.end(), entries.begin(), entries.end());
    trimGenshinHistoryMemory();

    QVariantList items;
    items.reserve(static_cast<qsizetype>(outcome.items.size()));
    for (const xieqian::core::GenshinItem &item : outcome.items) {
        items.append(genshinItemToVariant(item));
    }

    if (!canPersist) {
        emit storageWriteFailed(QStringLiteral("数据存储不可用，本次祈愿结果只保留在内存中"));
    }

    // 演示开关只生效一次：成功返回结果后清回 false。动画冻结期间推迟到 setWheelSpinning(false)
    // 再随 writeState 落盘；其它情况立即写 config.json。失败/回滚路径保留 true。
    if (demoRequested) {
        genshinDemoRadiance_ = false;
        if (wheelSpinning_) {
            deferredSave_ = true;
        } else if (!saveConfig()) {
            qWarning().noquote() << "[CFG] unable to persist cleared genshinDemoRadiance";
        }
        emit genshinSettingsChanged();
    }

    emit genshinResultReady(items);
    emit genshinStateChanged();
    emit genshinHistoryChanged();
    return items;
}

QVariantList BackendBridge::pullGenshinSingle()
{
    return performGenshinPull(1);
}

QVariantList BackendBridge::pullGenshinTen()
{
    return performGenshinPull(10);
}

QVariantList BackendBridge::genshinHistory()
{
    return buildGenshinHistoryList(kGenshinRecentHistoryLimit);
}

void BackendBridge::clearGenshinHistory()
{
    if (!stateLoaded_) {
        lastError_ = QStringLiteral("数据正在加载，请稍候再试");
        return;
    }
    if (genshinHistory_.empty()) {
        return;
    }
    genshinHistory_.clear();
    genshinHistoryRewritePending_ = true;
    saveState();
    if (!wheelSpinning_) {
        flushState();
    }
    emit genshinHistoryChanged();
}

void BackendBridge::resetGenshinPity()
{
    lastError_.clear();
    if (!stateLoaded_) {
        lastError_ = QStringLiteral("数据正在加载，请稍候再试");
        return;
    }
    const xieqian::core::GenshinPityState previous = genshinPity_;
    xieqian::core::GenshinPityState next = previous;
    // 只清保底/大保底/明光计数；totalPulls 累计与祈愿记录保留（契约约定）。
    next.pity5 = 0;
    next.pity4 = 0;
    next.guaranteedUP = false;
    next.radianceCounter = 0;
    next.normalize();

    const bool canPersist = storageReady_ && database_.isValid() && database_.isOpen();
    if (canPersist) {
        QString failure;
        bool ok = false;
        {
            TransactionFlag transactionFlag(transactionActive_);
            ok = xieqian::storage::runInTransaction(
                database_,
                [this, &next, &failure]() -> bool {
                    return upsertGenshinPityRow(next, failure);
                },
                &failure);
        }
        if (!ok) {
            genshinPity_ = previous;
            raiseStorageError(QStringLiteral("重置祈愿保底失败，已回滚：%1").arg(failure));
            lastError_ = storageError_;
            emit storageWriteFailed(storageError_);
            return;
        }
        noteWriteCommitted();
    }

    genshinPity_ = next;
    emit genshinStateChanged();
}

// ─────────────────────────────────────────────────────────────
// 名单
// ─────────────────────────────────────────────────────────────

void BackendBridge::requestRosterImport(const QString &filePath, const QString &requestId)
{
    lastError_.clear();

    if (!stateLoaded_) {
        lastError_ = QStringLiteral("数据正在加载，请稍候再试");
        emit rosterImportFinished(requestId, QVariantList{}, lastError_);
        return;
    }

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
            entry.insert(QStringLiteral("weight"),
                         static_cast<double>(participant.weight)
                             / static_cast<double>(xieqian::core::kWeightScale));
            entry.insert(QStringLiteral("weightMilli"),
                         QVariant::fromValue(static_cast<qlonglong>(participant.weight)));
            parsed.entries.append(entry);
        }
        return parsed;
    }));
}

int BackendBridge::appendEntriesToRoster(const QVariantList &entries)
{
    if (!stateLoaded_) {
        lastError_ = QStringLiteral("数据正在加载，请稍候再试");
        return 0;
    }
    if (entries.isEmpty()) {
        return 0;
    }

    // 同名同（或缺失）学号视为同一人；同名不同学号允许并存。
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

        bool hasWeight = false;
        double rawWeight = 1.0;
        if (entry.contains(QStringLiteral("weightMilli"))) {
            rawWeight = entry.value(QStringLiteral("weightMilli")).toDouble() / 1000.0;
            hasWeight = true;
        } else if (entry.contains(QStringLiteral("weight"))) {
            rawWeight = entry.value(QStringLiteral("weight")).toDouble();
            hasWeight = true;
        }
        if (hasWeight && std::isfinite(rawWeight) && rawWeight > 0.0) {
            const qint64 milli = clampMilli(
                static_cast<qint64>(std::llround(rawWeight * xieqian::core::kWeightScale)),
                xieqian::core::kMinWeightMilli);
            participant.weight = milli;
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
    participants.reserve(static_cast<qsizetype>(roster_->size()));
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
        entry.insert(QStringLiteral("weight"),
                     static_cast<double>(participant.weight)
                         / static_cast<double>(xieqian::core::kWeightScale));
        entry.insert(QStringLiteral("weightMilli"),
                     QVariant::fromValue(static_cast<qlonglong>(participant.weight)));
        entry.insert(QStringLiteral("effectiveWeight"), effectiveWeight(participant));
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

    // 与界面上的输入限制保持一致，越界值直接夹紧而不是静默丢弃。
    const double clamped = std::clamp(weight, 0.1, 1000.0);
    const qint64 milli = clampMilli(
        static_cast<qint64>(std::llround(clamped * xieqian::core::kWeightScale)),
        xieqian::core::kMinWeightMilli);
    const std::string key = id.toStdString();
    for (std::size_t index = 0; index < roster_->size(); ++index) {
        if (xieqian::core::participantId(roster_->at(index)) == key) {
            roster_->setWeight(index, milli);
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
// 设置与运行时信息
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
    emit motionEnabledChanged();
}

bool BackendBridge::genshinModeEnabled() const
{
    return genshinModeEnabled_;
}

void BackendBridge::setGenshinModeEnabled(bool enabled)
{
    if (genshinModeEnabled_ == enabled) {
        return;
    }
    genshinModeEnabled_ = enabled;
    saveState();
    emit genshinSettingsChanged();
}

bool BackendBridge::capturingRadianceEnabled() const
{
    return capturingRadianceEnabled_;
}

void BackendBridge::setCapturingRadianceEnabled(bool enabled)
{
    if (capturingRadianceEnabled_ == enabled) {
        return;
    }
    capturingRadianceEnabled_ = enabled;
    saveState();
    emit genshinSettingsChanged();
}

bool BackendBridge::genshinDemoRadiance() const
{
    return genshinDemoRadiance_;
}

void BackendBridge::setGenshinDemoRadiance(bool enabled)
{
    if (genshinDemoRadiance_ == enabled) {
        return;
    }
    genshinDemoRadiance_ = enabled;
    saveState();
    emit genshinSettingsChanged();
}

int BackendBridge::genshinQuality() const
{
    return genshinQuality_;
}

void BackendBridge::setGenshinQuality(int quality)
{
    const int next = std::clamp(quality, 0, 3);  // 0 自动 / 1 高 / 2 中 / 3 低
    if (genshinQuality_ == next) {
        return;
    }
    genshinQuality_ = next;
    saveState();
    emit genshinSettingsChanged();
}

bool BackendBridge::genshinFullTenPull() const
{
    return genshinFullTenPull_;
}

void BackendBridge::setGenshinFullTenPull(bool enabled)
{
    if (genshinFullTenPull_ == enabled) {
        return;
    }
    genshinFullTenPull_ = enabled;
    saveState();
    emit genshinSettingsChanged();
}

int BackendBridge::pity5() const
{
    return genshinPity_.pity5;
}

int BackendBridge::pity4() const
{
    return genshinPity_.pity4;
}

bool BackendBridge::guaranteedUP() const
{
    return genshinPity_.guaranteedUP;
}

int BackendBridge::radianceCounter() const
{
    return genshinPity_.radianceCounter;
}

int BackendBridge::genshinPulls() const
{
    return genshinPity_.totalPulls;
}

int BackendBridge::processMemoryMb() const
{
    return processMemoryMb_;
}

bool BackendBridge::storageMaintenanceBusy() const
{
    return storageMaintenanceBusy_;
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
    if (!stateLoaded_) {
        // 欢迎弹窗在慢启动窗口内触发：先记下，等真实配置/名单加载完成后再落盘。
        pendingFirstRunSeen_ = true;
        dirty_ = true;
        return;
    }
    saveState();
}

bool BackendBridge::storageReady() const
{
    // 对外语义：数据库已打开且首次状态加载成功；加载期间（慢 quick_check）UI 不显示“就绪”。
    return storageReady_ && stateLoaded_;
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
    // QElapsedTimer 基于性能计数器，不受系统时间调整影响；进程内单调即可满足倒计时需求。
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
    if (!stateLoaded_) {
        lastError_ = QStringLiteral("数据正在加载，请稍候再试");
        return false;
    }
    if (filePath.isEmpty()) {
        lastError_ = QStringLiteral("没有选择备份路径");
        return false;
    }

    QString path = filePath;
    if (!path.endsWith(QStringLiteral(".json"), Qt::CaseInsensitive)) {
        path += QStringLiteral(".json");
    }

    // QSaveFile 先写临时文件再原子替换，导出中途失败不会破坏已有备份。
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
            // 借主连接指针把已解析的 JSON 写进临时库，写完立即释放文件句柄。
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

            // 关闭前先把 WAL 合并回主库：随后要按文件字节把这份临时库复制成 data.db。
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
            closeDatabase();
            error = QStringLiteral("数据库无法读取，请确认文件未被占用");
            return false;
        }
        return true;
    }

    const QString backupPath = dbPath + QStringLiteral(".restore-backup");
    QFile::remove(backupPath);
    const bool hadCurrent = QFile::exists(dbPath);

    // Windows 上 QFile::copy 不会覆盖已有文件，先把旧库改名释放路径。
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
    if (!stateLoaded_) {
        lastError_ = QStringLiteral("数据正在加载，请稍候再试");
        return false;
    }
    if (filePath.isEmpty()) {
        lastError_ = QStringLiteral("没有选择备份文件");
        return false;
    }

    const bool sqliteBackup = looksLikeSqliteDatabase(filePath);
    QJsonObject root;
    QByteArray previousConfig;
    bool hadPreviousConfig = false;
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

        // JSON 备份会覆盖 config.json；先留一份旧配置，恢复失败时原样写回。
        QFile configFile(configFilePath());
        if (configFile.exists() && configFile.open(QIODevice::ReadOnly)) {
            previousConfig = configFile.readAll();
            hadPreviousConfig = true;
        }
    }

    const auto restorePreviousConfig = [this, sqliteBackup, hadPreviousConfig,
                                        previousConfig]() {
        if (sqliteBackup) {
            return;
        }
        const QString path = configFilePath();
        if (path.isEmpty()) {
            return;
        }
        if (!hadPreviousConfig) {
            QFile::remove(path);
            return;
        }
        QSaveFile file(path);
        if (file.open(QIODevice::WriteOnly)) {
            (void)file.write(previousConfig);
            (void)file.commit();
        }
    };

    // 恢复前先停止延迟落盘并合并 WAL，确保所有句柄都已释放。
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
        // SQLite 备份只承载业务数据；设置以 config.json 为准（JSON 备份才携带设置）。
        restored = replaceDatabaseFromFile(filePath, lastError_);
    } else {
        const QString tempPath = dataFilePath() + QStringLiteral(".restore-tmp");
        QFile::remove(tempPath);
        removeSqliteSidecars(tempPath);

        if (!buildDatabaseFromState(tempPath, root, lastError_)) {
            QFile::remove(tempPath);
            removeSqliteSidecars(tempPath);
            // 临时库构建失败时回到原数据库，避免内存里留下半套数据。
            restorePreviousConfig();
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
        if (!sqliteBackup) {
            // 替换失败时把旧 config.json 放回去，并重新载入内存配置。
            restorePreviousConfig();
            (void)openDatabase();
            (void)ensureSchema();
            (void)readState();
        }
        return false;
    }

    emit rosterUpdated();
    emit historyUpdated();
    emit customWheelsChanged();
    emit soundEnabledChanged();
    emit motionEnabledChanged();
    emit drawSettingsChanged();
    emit genshinStateChanged();
    emit genshinHistoryChanged();
    emit genshinSettingsChanged();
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
        // 新字段 weightMilli（整数）；同时保留 weight（1.0 = 1000）供旧版本读取。
        entry.insert(QStringLiteral("weightMilli"),
                     static_cast<qint64>(participant.weight));
        entry.insert(QStringLiteral("weight"),
                     static_cast<double>(participant.weight)
                         / static_cast<double>(xieqian::core::kWeightScale));
        roster.append(entry);
    }

    QJsonArray history;
    for (const HistoryEntry &record : history_) {
        QJsonObject entry;
        entry.insert(QStringLiteral("name"), record.name);
        entry.insert(QStringLiteral("time"), record.time);
        entry.insert(QStringLiteral("drawBatch"), record.drawBatch);
        entry.insert(QStringLiteral("pickIndex"), record.pickIndex);
        entry.insert(QStringLiteral("strategy"), record.strategy);
        entry.insert(QStringLiteral("randomValue"), static_cast<qint64>(record.randomValue));
        entry.insert(QStringLiteral("totalWeight"), static_cast<qint64>(record.totalWeight));
        entry.insert(QStringLiteral("pickedWeight"), static_cast<qint64>(record.pickedWeight));
        entry.insert(QStringLiteral("weightSnapshot"), record.weightSnapshot);
        entry.insert(QStringLiteral("poolSize"), record.poolSize);
        entry.insert(QStringLiteral("poolDigest"), record.poolDigest);
        entry.insert(QStringLiteral("fallback"), record.fallback);
        history.append(entry);
    }

    QJsonArray customWheels;
    for (const CustomWheel &wheel : customWheels_) {
        QJsonObject entry;
        entry.insert(QStringLiteral("name"), wheel.name);
        entry.insert(QStringLiteral("options"), QJsonArray::fromStringList(wheel.options));
        customWheels.append(entry);
    }

    QJsonArray roundState;
    for (const std::string &id : drawEngine_->drawnHistory()) {
        roundState.append(QString::fromStdString(id));
    }

    // 祈愿：保底对象 + 记录数组（与转盘 history 隔离）；备份/恢复必须完整往返。
    QJsonObject genshinPity;
    genshinPity.insert(QStringLiteral("pity5"), genshinPity_.pity5);
    genshinPity.insert(QStringLiteral("pity4"), genshinPity_.pity4);
    genshinPity.insert(QStringLiteral("guaranteedUP"), genshinPity_.guaranteedUP);
    genshinPity.insert(QStringLiteral("radianceCounter"), genshinPity_.radianceCounter);
    genshinPity.insert(QStringLiteral("totalPulls"), genshinPity_.totalPulls);

    QJsonArray genshinHistory;
    for (const GenshinHistoryEntry &record : genshinHistory_) {
        QJsonObject entry;
        entry.insert(QStringLiteral("time"), record.time);
        entry.insert(QStringLiteral("name"), record.name);
        entry.insert(QStringLiteral("rarity"), record.rarity);
        entry.insert(QStringLiteral("isFeatured"), record.isFeatured);
        entry.insert(QStringLiteral("isCapturingRadiance"), record.isCapturingRadiance);
        entry.insert(QStringLiteral("pity5"), record.pity5);
        entry.insert(QStringLiteral("pity4"), record.pity4);
        genshinHistory.append(entry);
    }

    QJsonObject root;
    root.insert(QStringLiteral("schemaVersion"), kSchemaVersion);
    root.insert(QStringLiteral("roster"), roster);
    root.insert(QStringLiteral("history"), history);
    root.insert(QStringLiteral("roundState"), roundState);
    root.insert(QStringLiteral("genshinPity"), genshinPity);
    root.insert(QStringLiteral("genshinHistory"), genshinHistory);
    root.insert(QStringLiteral("customWheels"), customWheels);
    root.insert(QStringLiteral("activeWheel"), activeWheelName_);
    root.insert(QStringLiteral("lastSelectedWheel"), lastSelectedWheel_);
    root.insert(QStringLiteral("soundEnabled"), soundEnabled_);
    root.insert(QStringLiteral("motionEnabled"), motionEnabled_);
    root.insert(QStringLiteral("drawCount"), drawCount_);
    root.insert(QStringLiteral("drawStrategy"), static_cast<int>(drawStrategy_));
    root.insert(QStringLiteral("firstRunSeen"), firstRunSeen_);
    root.insert(QStringLiteral("genshinModeEnabled"), genshinModeEnabled_);
    root.insert(QStringLiteral("capturingRadianceEnabled"), capturingRadianceEnabled_);
    root.insert(QStringLiteral("genshinDemoRadiance"), genshinDemoRadiance_);
    root.insert(QStringLiteral("genshinQuality"), genshinQuality_);
    root.insert(QStringLiteral("genshinFullTenPull"), genshinFullTenPull_);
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
        participant.weight = weightMilliFromJson(entry);

        if (!participant.name.empty()) {
            roster_->add(std::move(participant));
        }
    }

    history_.clear();
    for (const QJsonValue &value : root.value(QStringLiteral("history")).toArray()) {
        const QJsonObject entry = value.toObject();
        const QString name = entry.value(QStringLiteral("name")).toString();
        if (name.isEmpty()) {
            continue;
        }
        HistoryEntry record;
        record.name = name;
        record.time = entry.value(QStringLiteral("time")).toString();
        record.drawBatch = entry.value(QStringLiteral("drawBatch")).toString();
        record.pickIndex = entry.value(QStringLiteral("pickIndex")).toInt(0);
        record.strategy = entry.value(QStringLiteral("strategy")).toInt(0);
        record.randomValue = entry.value(QStringLiteral("randomValue")).toVariant().toLongLong();
        record.totalWeight = entry.value(QStringLiteral("totalWeight")).toVariant().toLongLong();
        record.pickedWeight = entry.value(QStringLiteral("pickedWeight")).toVariant().toLongLong();
        record.weightSnapshot = entry.value(QStringLiteral("weightSnapshot")).toString();
        record.poolSize = entry.value(QStringLiteral("poolSize")).toInt(0);
        record.poolDigest = entry.value(QStringLiteral("poolDigest")).toString();
        record.fallback = entry.value(QStringLiteral("fallback")).toBool(false);
        history_.push_back(std::move(record));
    }
    trimHistoryMemory();

    // 祈愿：旧备份（v1.2.8 及以前）没有 genshinPity / genshinHistory → 重置为默认，不报错。
    genshinPity_ = xieqian::core::GenshinPityState{};
    {
        const QJsonObject pity = root.value(QStringLiteral("genshinPity")).toObject();
        if (!pity.isEmpty()) {
            genshinPity_.pity5 = pity.value(QStringLiteral("pity5")).toInt(0);
            genshinPity_.pity4 = pity.value(QStringLiteral("pity4")).toInt(0);
            genshinPity_.guaranteedUP = pity.value(QStringLiteral("guaranteedUP")).toBool(false);
            genshinPity_.radianceCounter = pity.value(QStringLiteral("radianceCounter")).toInt(0);
            genshinPity_.totalPulls = pity.value(QStringLiteral("totalPulls")).toInt(0);
            genshinPity_.normalize();
        }
    }
    genshinHistory_.clear();
    for (const QJsonValue &value : root.value(QStringLiteral("genshinHistory")).toArray()) {
        const QJsonObject entry = value.toObject();
        GenshinHistoryEntry record;
        record.name = entry.value(QStringLiteral("name")).toString();
        if (record.name.isEmpty()) {
            continue;
        }
        record.time = entry.value(QStringLiteral("time")).toString();
        if (record.time.isEmpty()) {
            record.time = normalizedTimestamp();
        }
        const int rarity = entry.value(QStringLiteral("rarity")).toInt(3);
        record.rarity = (rarity == 4 || rarity == 5) ? rarity : 3;
        record.isFeatured = entry.value(QStringLiteral("isFeatured")).toBool(false);
        record.isCapturingRadiance =
            entry.value(QStringLiteral("isCapturingRadiance")).toBool(false);
        record.pity5 = std::clamp(entry.value(QStringLiteral("pity5")).toInt(0), 0, 90);
        record.pity4 = std::clamp(entry.value(QStringLiteral("pity4")).toInt(0), 0, 10);
        genshinHistory_.push_back(std::move(record));
    }
    trimGenshinHistoryMemory();

    applyConfigDefaults();
    (void)applyConfigObject(root, true);

    QStringList drawnIds;
    const QJsonArray roundState = root.value(QStringLiteral("roundState")).isArray()
                                      ? root.value(QStringLiteral("roundState")).toArray()
                                      : root.value(QStringLiteral("drawnHistory")).toArray();
    for (const QJsonValue &value : roundState) {
        const QString id = value.toString();
        if (!id.isEmpty()) {
            drawnIds.append(id);
        }
    }
    std::vector<std::string> drawnHistory;
    drawnHistory.reserve(static_cast<std::size_t>(drawnIds.size()));
    for (const QString &id : drawnIds) {
        drawnHistory.push_back(id.toStdString());
    }
    drawEngine_->setDrawnHistory(drawnHistory);

    historyRewritePending_ = true;
    roundStateRewritePending_ = true;
    genshinHistoryRewritePending_ = true;
    lastError_.clear();
}
