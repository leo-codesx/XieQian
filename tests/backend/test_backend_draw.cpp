#include <catch2/catch_test_macros.hpp>

#include <QCoreApplication>
#include <QDir>
#include <QEventLoop>
#include <QFile>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QSqlDatabase>
#include <QSqlError>
#include <QSqlQuery>
#include <QString>
#include <QTemporaryDir>
#include <QTimer>
#include <QVariantList>
#include <QVariantMap>

#include <algorithm>
#include <memory>

#include "backend_bridge.h"

namespace {

QCoreApplication &testApplication()
{
    // 同一进程内可能同时链接 tests/backend 与 tests/storage：复用已存在的 QCoreApplication，
    // 避免创建第二个实例（QCoreApplication 只允许一个，析构时会崩溃）。
    if (QCoreApplication *existing = QCoreApplication::instance()) {
        return *existing;
    }
    static int argc = 1;
    static char appName[] = "xieqian-tests";
    static char *argv[] = {appName, nullptr};
    static QCoreApplication app(argc, argv);
    return app;
}

void pumpEvents(int milliseconds = 80)
{
    QEventLoop loop;
    QTimer::singleShot(milliseconds, &loop, &QEventLoop::quit);
    loop.exec();
}

QString dataPath(const QTemporaryDir &dir)
{
    return dir.filePath(QStringLiteral("data.db"));
}

QVariantMap participantById(BackendBridge &bridge, const QString &id)
{
    for (const QVariant &value : bridge.getParticipantsWithStatus()) {
        const QVariantMap entry = value.toMap();
        if (entry.value(QStringLiteral("id")).toString() == id) {
            return entry;
        }
    }
    return {};
}

bool allParticipantsUndrawn(BackendBridge &bridge)
{
    for (const QVariant &value : bridge.getParticipantsWithStatus()) {
        if (value.toMap().value(QStringLiteral("isDrawn")).toBool()) {
            return false;
        }
    }
    return true;
}

QStringList addFour(BackendBridge &bridge)
{
    QVariantList entries;
    for (const QString &name : {QStringLiteral("苏婉宁"), QStringLiteral("林砚舟"),
                                QStringLiteral("顾南乔"), QStringLiteral("白清让")}) {
        QVariantMap entry;
        entry.insert(QStringLiteral("name"), name);
        entry.insert(QStringLiteral("studentId"), QStringLiteral("S-") + name);
        entries.append(entry);
    }
    REQUIRE(bridge.appendEntriesToRoster(entries) == 4);
    return {QStringLiteral("S-苏婉宁"), QStringLiteral("S-林砚舟"),
            QStringLiteral("S-顾南乔"), QStringLiteral("S-白清让")};
}

struct ScopedDataDir {
    QString previous;
    bool hadPrevious = false;

    explicit ScopedDataDir(const QTemporaryDir &dir)
    {
        if (qEnvironmentVariableIsSet("XIEQIAN_DATA_DIR")) {
            previous = qEnvironmentVariable("XIEQIAN_DATA_DIR");
            hadPrevious = true;
        }
        qputenv("XIEQIAN_DATA_DIR", dir.path().toUtf8());
    }

    ~ScopedDataDir()
    {
        if (hadPrevious) {
            qputenv("XIEQIAN_DATA_DIR", previous.toUtf8());
        } else {
            qunsetenv("XIEQIAN_DATA_DIR");
        }
    }
};

// 测试期间临时设置环境变量；析构恢复，避免 REQUIRE 失败后污染后续用例。
struct ScopedEnvVar {
    QByteArray name;
    QByteArray previous;
    bool hadPrevious = false;

    ScopedEnvVar(const char *key, const QByteArray &value) : name(key)
    {
        if (qEnvironmentVariableIsSet(key)) {
            previous = qgetenv(key);
            hadPrevious = true;
        }
        qputenv(key, value);
    }

    ~ScopedEnvVar()
    {
        if (hadPrevious) {
            qputenv(name.constData(), previous);
        } else {
            qunsetenv(name.constData());
        }
    }
};

void createLegacyV2Database(const QString &path, int userVersion = 2)
{
    const QString connection = QStringLiteral("xq_legacy_setup");
    {
        QSqlDatabase database = QSqlDatabase::addDatabase(QStringLiteral("QSQLITE"), connection);
        database.setDatabaseName(path);
        REQUIRE(database.open());
        QSqlQuery query(database);
        REQUIRE(query.exec(QStringLiteral(
            "CREATE TABLE roster ("
            "id INTEGER PRIMARY KEY AUTOINCREMENT,"
            "name TEXT NOT NULL,"
            "student_id TEXT NOT NULL DEFAULT '',"
            "group_name TEXT NOT NULL DEFAULT '',"
            "enabled INTEGER NOT NULL DEFAULT 1,"
            "weight REAL NOT NULL DEFAULT 1.0,"
            "draw_count INTEGER NOT NULL DEFAULT 0,"
            "streak INTEGER NOT NULL DEFAULT 0,"
            "position INTEGER NOT NULL DEFAULT 0)")));
        REQUIRE(query.exec(QStringLiteral(
            "CREATE TABLE history ("
            "id INTEGER PRIMARY KEY AUTOINCREMENT,"
            "name TEXT NOT NULL,"
            "created_at TEXT NOT NULL)")));
        REQUIRE(query.exec(QStringLiteral(
            "CREATE TABLE config (\"key\" TEXT PRIMARY KEY, \"value\" TEXT NOT NULL)")));
        REQUIRE(query.exec(QStringLiteral(
            "INSERT INTO roster(name, student_id, group_name, enabled, weight, draw_count, streak, position) "
            "VALUES('旧甲', 'L001', '一班', 1, 2.5, 4, 2, 0)")));
        REQUIRE(query.exec(QStringLiteral(
            "INSERT INTO roster(name, student_id, group_name, enabled, weight, draw_count, streak, position) "
            "VALUES('旧乙', 'L002', '二班', 0, 0.5, 0, 0, 1)")));
        REQUIRE(query.exec(QStringLiteral(
            "INSERT INTO history(name, created_at) VALUES('旧甲', '2026-01-01 10:00:00')")));
        REQUIRE(query.exec(QStringLiteral(
            "INSERT INTO config(\"key\", \"value\") VALUES"
            "('sound_enabled','0'),('motion_enabled','1'),('draw_strategy','2'),"
            "('draw_count','3'),('first_run_seen','1'),"
            "('custom_wheels','[{\"name\":\"旧转盘\",\"options\":[\"甲\",\"乙\"]}]'),"
            "('ai_api_key','should-not-survive'),('ai_base_url','https://example.invalid'),"
            "('dynamic_weights','1')")));
        REQUIRE(query.exec(QStringLiteral("PRAGMA user_version = %1").arg(userVersion)));
        database.close();
    }
    QSqlDatabase::removeDatabase(connection);
}

// v1.2.8 的 schema 3：已有整数权重与完整审计列，但还没有 genshin_pity / genshin_history。
void createLegacyV3Database(const QString &path)
{
    const QString connection = QStringLiteral("xq_legacy_v3_setup");
    {
        QSqlDatabase database = QSqlDatabase::addDatabase(QStringLiteral("QSQLITE"), connection);
        database.setDatabaseName(path);
        REQUIRE(database.open());
        QSqlQuery query(database);
        REQUIRE(query.exec(QStringLiteral(
            "CREATE TABLE roster ("
            "id INTEGER PRIMARY KEY AUTOINCREMENT,"
            "name TEXT NOT NULL,"
            "student_id TEXT NOT NULL DEFAULT '',"
            "group_name TEXT NOT NULL DEFAULT '',"
            "enabled INTEGER NOT NULL DEFAULT 1,"
            "weight_milli INTEGER NOT NULL DEFAULT 1000,"
            "position INTEGER NOT NULL DEFAULT 0)")));
        REQUIRE(query.exec(QStringLiteral(
            "CREATE TABLE history ("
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
            "fallback INTEGER NOT NULL DEFAULT 0)")));
        REQUIRE(query.exec(QStringLiteral(
            "CREATE TABLE round_state (participant_key TEXT PRIMARY KEY)")));
        REQUIRE(query.exec(QStringLiteral(
            "INSERT INTO roster(name, student_id, group_name, enabled, weight_milli, position) "
            "VALUES('旧甲', 'T301', '一班', 1, 1500, 0)")));
        REQUIRE(query.exec(QStringLiteral(
            "INSERT INTO roster(name, student_id, group_name, enabled, weight_milli, position) "
            "VALUES('旧乙', 'T302', '二班', 1, 2000, 1)")));
        REQUIRE(query.exec(QStringLiteral(
            "INSERT INTO history(name, created_at, draw_batch, pick_index, strategy, random_value, "
            "total_weight, picked_weight, pool_size) "
            "VALUES('旧甲', '2026-02-01 09:00:00', 'legacy-batch', 0, 2, 1500, 3500, 1500, 2)")));
        REQUIRE(query.exec(QStringLiteral(
            "INSERT INTO round_state(participant_key) VALUES('T301')")));
        REQUIRE(query.exec(QStringLiteral("PRAGMA user_version = 3")));
        database.close();
    }
    QSqlDatabase::removeDatabase(connection);
}

// v1.2.8 的 config.json 只有旧键；用于验证旧配置读入后祈愿设置使用默认值。
QJsonObject readConfigFile(const QString &path)
{
    QFile file(path);
    if (!file.open(QIODevice::ReadOnly)) {
        return {};
    }
    return QJsonDocument::fromJson(file.readAll()).object();
}

}  // namespace

TEST_CASE("Backend draw commits history, audit and round state atomically", "[backend][draw][audit]")
{
    (void)testApplication();
    QTemporaryDir dir;
    REQUIRE(dir.isValid());
    ScopedDataDir scope(dir);

    BackendBridge bridge;
    pumpEvents();
    REQUIRE(bridge.storageReady());
    REQUIRE(bridge.schemaVersion() == 4);
    REQUIRE(QFile::exists(dir.filePath(QStringLiteral("config.json"))));

    const QStringList ids = addFour(bridge);
    REQUIRE(ids.size() == 4);
    REQUIRE(bridge.rosterCount() == 4);
    bridge.updateParticipantWeight(ids[0], 2.5);
    bridge.updateParticipantWeight(ids[1], 0.5);
    bridge.updateParticipantWeight(ids[2], 1.0);
    bridge.updateParticipantWeight(ids[3], 2.0);
    bridge.updateDrawSettings(2, 2);  // 加权，一次 2 人

    const QVariantList winners = bridge.drawMultipleWinners();
    REQUIRE(winners.size() == 2);
    REQUIRE(winners[0].toString() != winners[1].toString());

    const QVariantList history = bridge.getHistory();
    REQUIRE(history.size() == 2);
    REQUIRE(history[0].toMap().value(QStringLiteral("name")).toString()
            == winners[1].toString());

    // 审计字段：同批共享 batch，首条保存完整权重快照与摘要，随机值落在总权重内。
    QSqlDatabase database = QSqlDatabase::database(QStringLiteral("xieqian_state"));
    REQUIRE(database.isOpen());
    QSqlQuery query(database);
    REQUIRE(query.exec(QStringLiteral(
        "SELECT name, draw_batch, pick_index, strategy, random_value, total_weight, "
        "picked_weight, weight_snapshot, pool_size, pool_digest, fallback "
        "FROM history ORDER BY id ASC")));
    QStringList batches;
    int rowCount = 0;
    while (query.next()) {
        ++rowCount;
        batches.append(query.value(1).toString());
        REQUIRE(query.value(3).toInt() == 2);
        REQUIRE(query.value(8).toInt() == 4);
        REQUIRE(query.value(9).toString().size() == 64);
        REQUIRE(query.value(10).toInt() == 0);
        const qint64 randomValue = query.value(4).toLongLong();
        const qint64 totalWeight = query.value(5).toLongLong();
        const qint64 pickedWeight = query.value(6).toLongLong();
        REQUIRE(randomValue >= 1);
        REQUIRE(randomValue <= totalWeight);
        REQUIRE(pickedWeight > 0);
        REQUIRE(pickedWeight <= xieqian::core::kMaxWeightMilli);
        if (rowCount == 1) {
            REQUIRE(query.value(2).toInt() == 0);
            const QJsonDocument snapshot =
                QJsonDocument::fromJson(query.value(7).toString().toUtf8());
            REQUIRE(snapshot.isArray());
            REQUIRE(snapshot.array().size() == 4);
        } else {
            REQUIRE(query.value(2).toInt() == 1);
            // 快照只挂在首条，避免同批多人重复存储。
            REQUIRE(query.value(7).toString().isEmpty());
        }
    }
    REQUIRE(rowCount == 2);
    REQUIRE(batches.size() == 2);
    REQUIRE(batches[0] == batches[1]);

    // 加权策略不写防连抽状态。
    QSqlQuery round(database);
    REQUIRE(round.exec(QStringLiteral("SELECT COUNT(*) FROM round_state")));
    REQUIRE(round.next());
    REQUIRE(round.value(0).toInt() == 0);
}

TEST_CASE("NoRepeat drawn set persists across restart and reset clears it", "[backend][draw][norepeat]")
{
    (void)testApplication();
    QTemporaryDir dir;
    REQUIRE(dir.isValid());
    ScopedDataDir scope(dir);

    QStringList firstWinners;
    QStringList secondWinners;
    {
        BackendBridge bridge;
        pumpEvents();
        REQUIRE(bridge.storageReady());
        addFour(bridge);
        bridge.updateDrawSettings(2, 1);
        for (const QVariant &value : bridge.drawMultipleWinners()) {
            firstWinners.append(value.toString());
        }
        REQUIRE(firstWinners.size() == 2);
        for (const QString &id : firstWinners) {
            // 通过姓名匹配学号，确认 isDrawn 已由引擎写回。
            const QVariantMap entry = participantById(bridge, QStringLiteral("S-") + id);
            REQUIRE(entry.value(QStringLiteral("isDrawn")).toBool());
        }
        pumpEvents();
    }

    {
        BackendBridge bridge;
        pumpEvents();
        REQUIRE(bridge.storageReady());
        REQUIRE(bridge.getHistory().size() == 2);
        for (const QVariant &value : bridge.getParticipantsWithStatus()) {
            const QVariantMap entry = value.toMap();
            const bool expected = firstWinners.contains(entry.value(QStringLiteral("name")).toString());
            REQUIRE(entry.value(QStringLiteral("isDrawn")).toBool() == expected);
        }

        // 重启后继续防连抽：剩余 2 人应全部被抽到，不与上一轮重复。
        for (const QVariant &value : bridge.drawMultipleWinners()) {
            secondWinners.append(value.toString());
        }
        REQUIRE(secondWinners.size() == 2);
        for (const QString &name : secondWinners) {
            REQUIRE_FALSE(firstWinners.contains(name));
        }
        REQUIRE(bridge.getHistory().size() == 4);

        bridge.resetDrawStats();
        REQUIRE(allParticipantsUndrawn(bridge));
        pumpEvents();
    }

    {
        BackendBridge bridge;
        pumpEvents();
        REQUIRE(bridge.storageReady());
        REQUIRE(allParticipantsUndrawn(bridge));
        QSqlQuery query(QSqlDatabase::database(QStringLiteral("xieqian_state")));
        REQUIRE(query.exec(QStringLiteral("SELECT COUNT(*) FROM round_state")));
        REQUIRE(query.next());
        REQUIRE(query.value(0).toInt() == 0);
    }
}

TEST_CASE("Failed history write rolls back draw and NoRepeat state", "[backend][draw][transaction]")
{
    (void)testApplication();
    QTemporaryDir dir;
    REQUIRE(dir.isValid());
    ScopedDataDir scope(dir);

    BackendBridge bridge;
    pumpEvents();
    REQUIRE(bridge.storageReady());
    addFour(bridge);
    bridge.updateDrawSettings(1, 1);

    // 破坏历史表，模拟抽奖事务中途写入失败。
    QSqlDatabase database = QSqlDatabase::database(QStringLiteral("xieqian_state"));
    REQUIRE(database.isOpen());
    {
        QSqlQuery drop(database);
        REQUIRE(drop.exec(QStringLiteral("DROP TABLE history")));
    }

    const QString winner = bridge.drawWinner();
    REQUIRE(winner.isEmpty());
    REQUIRE(bridge.getHistory().isEmpty());
    REQUIRE(allParticipantsUndrawn(bridge));
    REQUIRE_FALSE(bridge.storageError().isEmpty());

    QSqlQuery round(database);
    REQUIRE(round.exec(QStringLiteral("SELECT COUNT(*) FROM round_state")));
    REQUIRE(round.next());
    REQUIRE(round.value(0).toInt() == 0);
}

TEST_CASE("Custom wheel draw records history and audit", "[backend][draw][custom]")
{
    (void)testApplication();
    QTemporaryDir dir;
    REQUIRE(dir.isValid());
    ScopedDataDir scope(dir);

    BackendBridge bridge;
    pumpEvents();
    REQUIRE(bridge.storageReady());

    const QString winner = bridge.drawCustomOption({QStringLiteral("火锅"), QStringLiteral("烧烤"),
                                                   QStringLiteral("日料")});
    REQUIRE((winner == QStringLiteral("火锅") || winner == QStringLiteral("烧烤")
             || winner == QStringLiteral("日料")));
    REQUIRE(bridge.getHistory().size() == 1);
    REQUIRE(bridge.getHistory().first().toMap().value(QStringLiteral("name")).toString() == winner);

    QSqlQuery query(QSqlDatabase::database(QStringLiteral("xieqian_state")));
    REQUIRE(query.exec(QStringLiteral(
        "SELECT strategy, pool_size, weight_snapshot, random_value, total_weight "
        "FROM history ORDER BY id DESC LIMIT 1")));
    REQUIRE(query.next());
    REQUIRE(query.value(0).toInt() == 0);
    REQUIRE(query.value(1).toInt() == 3);
    REQUIRE(query.value(3).toLongLong() >= 0);
    REQUIRE(query.value(3).toLongLong() < query.value(4).toLongLong());
    const QJsonDocument snapshot = QJsonDocument::fromJson(query.value(2).toString().toUtf8());
    REQUIRE(snapshot.isArray());
    REQUIRE(snapshot.array().size() == 3);
}

TEST_CASE("JSON backup restores settings, custom wheels and audit history", "[backend][backup]")
{
    (void)testApplication();
    QTemporaryDir sourceDir;
    QTemporaryDir targetDir;
    REQUIRE(sourceDir.isValid());
    REQUIRE(targetDir.isValid());
    const QString backupPath = sourceDir.filePath(QStringLiteral("xieqian-backup.json"));

    {
        ScopedDataDir scope(sourceDir);
        BackendBridge bridge;
        pumpEvents();
        REQUIRE(bridge.storageReady());
        addFour(bridge);
        bridge.setSoundEnabled(false);
        bridge.updateDrawSettings(1, 1);
        REQUIRE(bridge.saveCustomWheel(QStringLiteral("课间活动"),
                                       {QStringLiteral("猜谜"), QStringLiteral("接龙")}));
        REQUIRE_FALSE(bridge.drawWinner().isEmpty());
        REQUIRE(bridge.exportData(backupPath));
    }

    {
        QFile file(backupPath);
        REQUIRE(file.open(QIODevice::ReadOnly));
        const QJsonDocument document = QJsonDocument::fromJson(file.readAll());
        REQUIRE(document.isObject());
        const QJsonObject root = document.object();
        REQUIRE(root.value(QStringLiteral("schemaVersion")).toInt() == 4);
        REQUIRE_FALSE(root.contains(QStringLiteral("aiConfig")));
        REQUIRE_FALSE(root.contains(QStringLiteral("dynamicWeights")));
        REQUIRE(root.value(QStringLiteral("history")).toArray().size() == 1);
        const QJsonObject historyEntry = root.value(QStringLiteral("history")).toArray().first().toObject();
        REQUIRE(historyEntry.contains(QStringLiteral("randomValue")));
        REQUIRE(historyEntry.contains(QStringLiteral("weightSnapshot")));
        REQUIRE_FALSE(historyEntry.value(QStringLiteral("poolDigest")).toString().isEmpty());
        REQUIRE(root.value(QStringLiteral("roundState")).toArray().size() == 1);
    }

    {
        ScopedDataDir scope(targetDir);
        BackendBridge bridge;
        pumpEvents();
        REQUIRE(bridge.storageReady());
        REQUIRE(bridge.importData(backupPath));
        REQUIRE(bridge.rosterCount() == 4);
        REQUIRE(bridge.getHistory().size() == 1);
        REQUIRE_FALSE(bridge.soundEnabled());
        REQUIRE(bridge.customWheels().size() == 1);
        REQUIRE(bridge.customWheels().first().toMap().value(QStringLiteral("name")).toString()
                == QStringLiteral("课间活动"));
        REQUIRE(bridge.drawStrategy() == 1);

        QSqlQuery query(QSqlDatabase::database(QStringLiteral("xieqian_state")));
        REQUIRE(query.exec(QStringLiteral("SELECT COUNT(*), MIN(pool_size), MIN(pool_digest) "
                                          "FROM history")));
        REQUIRE(query.next());
        REQUIRE(query.value(0).toInt() == 1);
        REQUIRE(query.value(1).toInt() == 4);
        REQUIRE(query.value(2).toString().size() == 64);
    }
}

TEST_CASE("Legacy schema 2 database migrates weights and config without AI keys", "[backend][migration]")
{
    (void)testApplication();
    QTemporaryDir dir;
    REQUIRE(dir.isValid());
    createLegacyV2Database(dataPath(dir));
    ScopedDataDir scope(dir);

    BackendBridge bridge;
    pumpEvents();
    REQUIRE(bridge.storageReady());
    REQUIRE(bridge.schemaVersion() == 4);
    REQUIRE(bridge.rosterCount() == 2);

    const QVariantMap first = participantById(bridge, QStringLiteral("L001"));
    const QVariantMap second = participantById(bridge, QStringLiteral("L002"));
    REQUIRE(first.value(QStringLiteral("name")).toString() == QStringLiteral("旧甲"));
    REQUIRE(first.value(QStringLiteral("weight")).toDouble() == 2.5);
    REQUIRE(first.value(QStringLiteral("enabled")).toBool());
    REQUIRE_FALSE(first.contains(QStringLiteral("drawCount")));
    REQUIRE_FALSE(first.contains(QStringLiteral("streak")));
    REQUIRE(second.value(QStringLiteral("weight")).toDouble() == 0.5);
    REQUIRE_FALSE(second.value(QStringLiteral("enabled")).toBool());

    REQUIRE(bridge.getHistory().size() == 1);
    REQUIRE_FALSE(bridge.soundEnabled());
    REQUIRE(bridge.drawStrategy() == 2);
    REQUIRE(bridge.drawCount() == 3);
    REQUIRE_FALSE(bridge.isFirstRun());
    REQUIRE(bridge.customWheels().size() == 1);
    REQUIRE(bridge.customWheels().first().toMap().value(QStringLiteral("name")).toString()
            == QStringLiteral("旧转盘"));

    // 旧 REAL 权重已转成千分位整数；旧历史补默认审计列；旧 Config 表迁移成 config.json。
    QSqlDatabase database = QSqlDatabase::database(QStringLiteral("xieqian_state"));
    QSqlQuery query(database);
    REQUIRE(query.exec(QStringLiteral("SELECT student_id, weight_milli FROM roster ORDER BY position")));
    REQUIRE(query.next());
    REQUIRE(query.value(0).toString() == QStringLiteral("L001"));
    REQUIRE(query.value(1).toLongLong() == 2500);
    REQUIRE(query.next());
    REQUIRE(query.value(1).toLongLong() == 500);

    REQUIRE(query.exec(QStringLiteral("SELECT draw_batch, strategy, pool_digest FROM history")));
    REQUIRE(query.next());
    REQUIRE(query.value(0).toString().isEmpty());
    REQUIRE(query.value(1).toInt() == 0);
    REQUIRE(query.value(2).toString().isEmpty());

    QFile configFile(dir.filePath(QStringLiteral("config.json")));
    REQUIRE(configFile.open(QIODevice::ReadOnly));
    const QByteArray configBytes = configFile.readAll();
    REQUIRE_FALSE(configBytes.contains("should-not-survive"));
    REQUIRE_FALSE(configBytes.contains("example.invalid"));
    REQUIRE_FALSE(configBytes.contains("dynamicWeights"));
    const QJsonObject config = QJsonDocument::fromJson(configBytes).object();
    REQUIRE(config.value(QStringLiteral("soundEnabled")).toBool(true) == false);
    REQUIRE(config.value(QStringLiteral("drawStrategy")).toInt() == 2);
    REQUIRE(config.value(QStringLiteral("drawCount")).toInt() == 3);

    // 旧配置没有祈愿键 → 新设置取默认值并随 config.json 落盘；旧库迁移后祈愿状态为默认空。
    REQUIRE(bridge.genshinModeEnabled());
    REQUIRE(bridge.capturingRadianceEnabled());
    REQUIRE_FALSE(bridge.genshinDemoRadiance());
    REQUIRE(bridge.genshinQuality() == 0);
    REQUIRE_FALSE(bridge.genshinFullTenPull());
    REQUIRE(config.value(QStringLiteral("genshinModeEnabled")).toBool(false) == true);
    REQUIRE(config.value(QStringLiteral("capturingRadianceEnabled")).toBool(false) == true);
    REQUIRE(config.value(QStringLiteral("genshinDemoRadiance")).toBool(true) == false);
    REQUIRE(config.value(QStringLiteral("genshinQuality")).toInt(-1) == 0);
    REQUIRE(config.value(QStringLiteral("genshinFullTenPull")).toBool(true) == false);
    REQUIRE(bridge.pity5() == 0);
    REQUIRE(bridge.pity4() == 0);
    REQUIRE_FALSE(bridge.guaranteedUP());
    REQUIRE(bridge.radianceCounter() == 0);
    REQUIRE(bridge.genshinPulls() == 0);
    REQUIRE(bridge.genshinHistory().isEmpty());

    // 迁移后的库仍能正常抽奖并写入审计。
    REQUIRE_FALSE(bridge.drawWinner().isEmpty());
    REQUIRE(bridge.getHistory().size() == 2);
    QSqlQuery audit(database);
    REQUIRE(audit.exec(QStringLiteral(
        "SELECT strategy, pool_size, pool_digest FROM history ORDER BY id DESC LIMIT 1")));
    REQUIRE(audit.next());
    REQUIRE(audit.value(0).toInt() == 2);
    REQUIRE(audit.value(1).toInt() == 1);
    REQUIRE(audit.value(2).toString().size() == 64);
}

TEST_CASE("Legacy schema 1 database migrates to v4 and adds genshin tables", "[backend][migration][genshin]")
{
    (void)testApplication();
    QTemporaryDir dir;
    REQUIRE(dir.isValid());
    createLegacyV2Database(dataPath(dir), 1);
    ScopedDataDir scope(dir);

    BackendBridge bridge;
    pumpEvents();
    REQUIRE(bridge.storageReady());
    REQUIRE(bridge.schemaVersion() == 4);
    REQUIRE(bridge.rosterCount() == 2);
    REQUIRE(participantById(bridge, QStringLiteral("L001")).value(QStringLiteral("weight")).toDouble()
            == 2.5);
    REQUIRE(bridge.getHistory().size() == 1);
    REQUIRE_FALSE(bridge.soundEnabled());
    REQUIRE(bridge.drawStrategy() == 2);
    REQUIRE(bridge.drawCount() == 3);

    // 旧库补建祈愿表；默认状态干净，旧数据不被祈愿污染。
    REQUIRE(bridge.genshinPulls() == 0);
    REQUIRE(bridge.genshinHistory().isEmpty());
    REQUIRE(bridge.genshinModeEnabled());
    const QVariantList items = bridge.pullGenshinTen();
    REQUIRE(items.size() == 10);
    REQUIRE(bridge.genshinPulls() == 10);
    REQUIRE(bridge.genshinHistory().size() == 10);

    QSqlDatabase database = QSqlDatabase::database(QStringLiteral("xieqian_state"));
    QSqlQuery genshin(database);
    REQUIRE(genshin.exec(QStringLiteral("SELECT COUNT(*) FROM genshin_history")));
    REQUIRE(genshin.next());
    REQUIRE(genshin.value(0).toInt() == 10);
    QSqlQuery wheel(database);
    REQUIRE(wheel.exec(QStringLiteral("SELECT COUNT(*) FROM history")));
    REQUIRE(wheel.next());
    REQUIRE(wheel.value(0).toInt() == 1);
}

TEST_CASE("Legacy schema 3 database migrates in place to v4 with genshin tables", "[backend][migration][genshin]")
{
    (void)testApplication();
    QTemporaryDir dir;
    REQUIRE(dir.isValid());
    createLegacyV3Database(dataPath(dir));
    ScopedDataDir scope(dir);

    BackendBridge bridge;
    pumpEvents();
    REQUIRE(bridge.storageReady());
    REQUIRE(bridge.schemaVersion() == 4);

    // 旧数据完整保留（名单权重、历史审计、防连抽状态）。
    REQUIRE(bridge.rosterCount() == 2);
    REQUIRE(bridge.getHistory().size() == 1);
    const QVariantMap legacy = participantById(bridge, QStringLiteral("T301"));
    REQUIRE(legacy.value(QStringLiteral("name")).toString() == QStringLiteral("旧甲"));
    REQUIRE(legacy.value(QStringLiteral("weight")).toDouble() == 1.5);
    REQUIRE(legacy.value(QStringLiteral("isDrawn")).toBool());
    REQUIRE_FALSE(participantById(bridge, QStringLiteral("T302"))
                      .value(QStringLiteral("isDrawn"))
                      .toBool());

    // 新表已建立，祈愿状态默认干净。
    QSqlDatabase database = QSqlDatabase::database(QStringLiteral("xieqian_state"));
    REQUIRE(database.isOpen());
    {
        QSqlQuery tables(database);
        REQUIRE(tables.exec(QStringLiteral(
            "SELECT name FROM sqlite_master WHERE type = 'table' "
            "AND name IN ('genshin_pity', 'genshin_history') ORDER BY name")));
        REQUIRE(tables.next());
        REQUIRE(tables.value(0).toString() == QStringLiteral("genshin_history"));
        REQUIRE(tables.next());
        REQUIRE(tables.value(0).toString() == QStringLiteral("genshin_pity"));
        REQUIRE_FALSE(tables.next());
    }
    REQUIRE(bridge.pity5() == 0);
    REQUIRE(bridge.pity4() == 0);
    REQUIRE_FALSE(bridge.guaranteedUP());
    REQUIRE(bridge.radianceCounter() == 0);
    REQUIRE(bridge.genshinPulls() == 0);
    REQUIRE(bridge.genshinHistory().isEmpty());
    {
        QSqlQuery count(database);
        REQUIRE(count.exec(QStringLiteral("SELECT COUNT(*) FROM genshin_history")));
        REQUIRE(count.next());
        REQUIRE(count.value(0).toInt() == 0);
    }

    // 迁移后立即可祈愿并落库，且不污染转盘 history 表。
    const QVariantList items = bridge.pullGenshinSingle();
    REQUIRE(items.size() == 1);
    REQUIRE(bridge.genshinPulls() == 1);
    REQUIRE(bridge.genshinHistory().size() == 1);
    {
        QSqlQuery wheel(database);
        REQUIRE(wheel.exec(QStringLiteral("SELECT COUNT(*) FROM history")));
        REQUIRE(wheel.next());
        REQUIRE(wheel.value(0).toInt() == 1);
        QSqlQuery genshin(database);
        REQUIRE(genshin.exec(QStringLiteral("SELECT COUNT(*) FROM genshin_history")));
        REQUIRE(genshin.next());
        REQUIRE(genshin.value(0).toInt() == 1);
        QSqlQuery pity(database);
        REQUIRE(pity.exec(QStringLiteral("SELECT total_pulls FROM genshin_pity WHERE id = 1")));
        REQUIRE(pity.next());
        REQUIRE(pity.value(0).toInt() == 1);
    }

    // 旧防连抽状态在迁移后仍生效：再抽只能抽到未中签的 T302。
    bridge.updateDrawSettings(1, 1);
    REQUIRE(bridge.drawWinner() == QStringLiteral("旧乙"));
    QSqlQuery round(database);
    REQUIRE(round.exec(QStringLiteral("SELECT COUNT(*) FROM round_state")));
    REQUIRE(round.next());
    REQUIRE(round.value(0).toInt() == 2);
}

TEST_CASE("WAL stays below 8MB across 500 draws and history queries remain healthy", "[backend][wal][maintenance]")
{
    (void)testApplication();
    QTemporaryDir dir;
    REQUIRE(dir.isValid());
    ScopedDataDir scope(dir);

    BackendBridge bridge;
    pumpEvents();
    REQUIRE(bridge.storageReady());
    addFour(bridge);

    // 持续写 500 次抽奖事务；每 10 抽让事件循环处理一次排队的 checkpoint。
    constexpr int kTotalDraws = 500;
    qint64 maxWalDuringRun = 0;
    for (int i = 0; i < kTotalDraws; ++i) {
        REQUIRE_FALSE(bridge.drawWinner().isEmpty());
        if ((i + 1) % 10 == 0) {
            pumpEvents(2);
        }
        maxWalDuringRun = std::max(maxWalDuringRun, bridge.walSizeBytes());
    }
    REQUIRE(maxWalDuringRun < 8LL * 1024 * 1024);
    REQUIRE(bridge.walSizeBytes() < 8LL * 1024 * 1024);

    // 历史查询正常：内存与数据库都是 500 条，仍可读取明细。
    REQUIRE(bridge.getHistory().size() == kTotalDraws);
    QSqlDatabase database = QSqlDatabase::database(QStringLiteral("xieqian_state"));
    REQUIRE(database.isOpen());
    {
        QSqlQuery count(database);
        REQUIRE(count.exec(QStringLiteral("SELECT COUNT(*) FROM history")));
        REQUIRE(count.next());
        REQUIRE(count.value(0).toInt() == kTotalDraws);
    }
    {
        QSqlQuery latest(database);
        REQUIRE(latest.exec(QStringLiteral(
            "SELECT name, pool_size, pool_digest FROM history ORDER BY id DESC LIMIT 1")));
        REQUIRE(latest.next());
        REQUIRE_FALSE(latest.value(0).toString().isEmpty());
        REQUIRE(latest.value(1).toInt() == 4);
        REQUIRE(latest.value(2).toString().size() == 64);
    }

    // 主动维护可执行且 WAL 受控；祈愿表未被抽奖写入。
    REQUIRE(bridge.runStorageMaintenance());
    REQUIRE(bridge.walSizeBytes() < 8LL * 1024 * 1024);
    {
        QSqlQuery genshin(database);
        REQUIRE(genshin.exec(QStringLiteral("SELECT COUNT(*) FROM genshin_history")));
        REQUIRE(genshin.next());
        REQUIRE(genshin.value(0).toInt() == 0);
    }
}

TEST_CASE("Storage maintenance escalates to FULL and TRUNCATE when WAL exceeds 8MB", "[backend][wal][maintenance]")
{
    (void)testApplication();
    QTemporaryDir dir;
    REQUIRE(dir.isValid());
    ScopedDataDir scope(dir);

    BackendBridge bridge;
    pumpEvents();
    REQUIRE(bridge.storageReady());
    addFour(bridge);
    REQUIRE_FALSE(bridge.drawWinner().isEmpty());

    QSqlDatabase database = QSqlDatabase::database(QStringLiteral("xieqian_state"));
    REQUIRE(database.isOpen());
    // 直接写一条 9MB 审计快照，把 WAL 推过 8MB 阈值（configureConnection 已关闭自动 checkpoint）。
    const QString bigSnapshot(9 * 1024 * 1024, QLatin1Char('x'));
    {
        QSqlQuery insert(database);
        REQUIRE(insert.prepare(QStringLiteral(
            "INSERT INTO history(name, created_at, weight_snapshot) VALUES(?, ?, ?)")));
        insert.bindValue(0, QStringLiteral("超大快照"));
        insert.bindValue(1, QStringLiteral("2026-03-01 00:00:00"));
        insert.bindValue(2, bigSnapshot);
        REQUIRE(insert.exec());
    }
    const qint64 walBefore = bridge.walSizeBytes();
    REQUIRE(walBefore > 8LL * 1024 * 1024);

    // 超过 8MB：先 FULL；FULL 不截断文件，仍超阈值 → TRUNCATE 回收。
    REQUIRE(bridge.runStorageMaintenance());
    const qint64 walAfter = bridge.walSizeBytes();
    REQUIRE(walAfter < 8LL * 1024 * 1024);
    REQUIRE(walAfter < walBefore);

    // 数据完整，仍可查询与继续抽奖。
    {
        QSqlQuery count(database);
        REQUIRE(count.exec(QStringLiteral("SELECT COUNT(*) FROM history")));
        REQUIRE(count.next());
        REQUIRE(count.value(0).toInt() == 2);
        QSqlQuery big(database);
        REQUIRE(big.exec(QStringLiteral(
            "SELECT LENGTH(weight_snapshot) FROM history WHERE name = '超大快照'")));
        REQUIRE(big.next());
        REQUIRE(big.value(0).toLongLong() == 9LL * 1024 * 1024);
    }
    REQUIRE_FALSE(bridge.drawWinner().isEmpty());
    REQUIRE(bridge.getHistory().size() == 2);
}

TEST_CASE("Wheel spin freezes debounced saves and checkpoint until release", "[backend][freeze][wal]")
{
    (void)testApplication();
    QTemporaryDir dir;
    REQUIRE(dir.isValid());
    ScopedDataDir scope(dir);

    BackendBridge bridge;
    pumpEvents();
    REQUIRE(bridge.storageReady());
    const QString configPath = dir.filePath(QStringLiteral("config.json"));
    REQUIRE(readConfigFile(configPath).value(QStringLiteral("soundEnabled")).toBool(true));
    REQUIRE(readConfigFile(configPath).value(QStringLiteral("drawCount")).toInt(1) == 1);

    // 动画期间：设置改动只进内存，不落 config.json；checkpoint 被拒绝并挂起。
    bridge.setWheelSpinning(true);
    bridge.setSoundEnabled(false);
    bridge.updateDrawSettings(3, 1);
    bridge.setGenshinQuality(2);
    pumpEvents(350);
    {
        const QJsonObject frozen = readConfigFile(configPath);
        REQUIRE(frozen.value(QStringLiteral("soundEnabled")).toBool(true) == true);
        REQUIRE(frozen.value(QStringLiteral("drawCount")).toInt(1) == 1);
        REQUIRE(frozen.value(QStringLiteral("genshinQuality")).toInt(0) == 0);
    }
    REQUIRE_FALSE(bridge.runStorageMaintenance());

    // 释放后立即补做落盘（无需等待 debounce）；引擎仍可正常维护。
    bridge.setWheelSpinning(false);
    {
        const QJsonObject released = readConfigFile(configPath);
        REQUIRE(released.value(QStringLiteral("soundEnabled")).toBool(true) == false);
        REQUIRE(released.value(QStringLiteral("drawCount")).toInt(0) == 3);
        REQUIRE(released.value(QStringLiteral("genshinQuality")).toInt(0) == 2);
    }
    REQUIRE(bridge.runStorageMaintenance());
}

TEST_CASE("requestHistory delivers history through historyReady asynchronously", "[backend][history][async]")
{
    (void)testApplication();
    QTemporaryDir dir;
    REQUIRE(dir.isValid());
    ScopedDataDir scope(dir);

    BackendBridge bridge;
    pumpEvents();
    REQUIRE(bridge.storageReady());
    addFour(bridge);
    for (int i = 0; i < 3; ++i) {
        REQUIRE_FALSE(bridge.drawWinner().isEmpty());
    }

    struct Reply {
        bool received = false;
        QString requestId;
        QVariantList history;
    } reply;

    QEventLoop loop;
    QTimer timeout;
    timeout.setSingleShot(true);
    QObject::connect(&timeout, &QTimer::timeout, &loop, &QEventLoop::quit);
    QObject::connect(&bridge, &BackendBridge::historyReady, &loop,
                     [&reply, &loop](const QString &requestId, const QVariantList &history) {
                         reply.received = true;
                         reply.requestId = requestId;
                         reply.history = history;
                         loop.quit();
                     });
    timeout.start(5000);
    bridge.requestHistory(QStringLiteral("req-async-1"));
    // 异步：调用返回时事件循环尚未运行，信号不应已同步触发。
    REQUIRE_FALSE(reply.received);
    loop.exec();
    timeout.stop();

    REQUIRE(reply.received);
    REQUIRE(reply.requestId == QStringLiteral("req-async-1"));
    const QVariantList expected = bridge.getHistory();
    REQUIRE(expected.size() == 3);
    REQUIRE(reply.history.size() == expected.size());
    for (int i = 0; i < expected.size(); ++i) {
        REQUIRE(reply.history.at(i).toMap().value(QStringLiteral("name")).toString()
                == expected.at(i).toMap().value(QStringLiteral("name")).toString());
        REQUIRE(reply.history.at(i).toMap().value(QStringLiteral("time")).toString()
                == expected.at(i).toMap().value(QStringLiteral("time")).toString());
    }
}

TEST_CASE("processMemoryMb reports process RSS on supported platforms", "[backend][memory]")
{
    (void)testApplication();
    QTemporaryDir dir;
    REQUIRE(dir.isValid());
    ScopedDataDir scope(dir);

    BackendBridge bridge;
    pumpEvents();
#if defined(Q_OS_LINUX) || defined(Q_OS_ANDROID) || defined(Q_OS_WIN)
    REQUIRE(bridge.processMemoryMb() > 0);
#else
    // macOS 等未实现平台返回 0，不启用阈值告警。
    REQUIRE(bridge.processMemoryMb() >= 0);
#endif
}

TEST_CASE("Slow startup health check never writes empty state before first load",
          "[backend][startup][regression]")
{
    (void)testApplication();
    QTemporaryDir dir;
    REQUIRE(dir.isValid());
    ScopedDataDir scope(dir);
    const QString configPath = dir.filePath(QStringLiteral("config.json"));

    // 先造一份真实数据：4 人名单、关闭声音、3 人抽、祈愿 1 抽；首启标记保持 false（模拟新用户欢迎）。
    {
        BackendBridge seed;
        pumpEvents();
        REQUIRE(seed.storageReady());
        REQUIRE(addFour(seed).size() == 4);
        seed.setSoundEnabled(false);
        seed.updateDrawSettings(3, 2);
        REQUIRE(seed.pullGenshinSingle().size() == 1);
    }
    REQUIRE_FALSE(readConfigFile(configPath).value(QStringLiteral("firstRunSeen")).toBool(true));
    REQUIRE_FALSE(readConfigFile(configPath).value(QStringLiteral("soundEnabled")).toBool(true));

    // 让 quick_check 超过主线程 80ms 等待窗口，复现慢盘/大库启动。
    ScopedEnvVar slowHealth("XIEQIAN_TEST_HEALTH_DELAY_MS", "500");
    {
        BackendBridge bridge;
        // 超时窗口已过但真实状态尚未加载：不对外宣称就绪；config 已预读，欢迎判断正确。
        REQUIRE_FALSE(bridge.storageReady());
        REQUIRE(bridge.isFirstRun());
        REQUIRE_FALSE(bridge.soundEnabled());
        REQUIRE(bridge.drawCount() == 3);

        // 加载窗口内：欢迎弹窗触发 markFirstRunSeen()，改一项设置，并尝试抽奖/祈愿。
        // 这些动作都不能以空内存覆盖数据库；抽奖/祈愿应被明确拒绝而不是返回“内存结果”。
        bridge.markFirstRunSeen();
        bridge.setMotionEnabled(false);
        REQUIRE(bridge.drawWinner().isEmpty());
        REQUIRE(bridge.drawMultipleWinners().isEmpty());
        REQUIRE(bridge.pullGenshinSingle().isEmpty());
        REQUIRE(bridge.pullGenshinTen().isEmpty());
        REQUIRE(bridge.getHistory().isEmpty());

        pumpEvents(900);
        REQUIRE(bridge.storageReady());
        REQUIRE_FALSE(bridge.isFirstRun());
        REQUIRE(bridge.rosterCount() == 4);
        REQUIRE(bridge.genshinPulls() == 1);
        REQUIRE(bridge.genshinHistory().size() == 1);
        REQUIRE_FALSE(bridge.soundEnabled());
        REQUIRE(bridge.drawCount() == 3);
        REQUIRE_FALSE(bridge.motionEnabled());

        // 加载前的欢迎标记 / 设置改动在加载完成后补写；真实名单与祈愿保底仍在库中。
        pumpEvents(400);
        const QJsonObject config = readConfigFile(configPath);
        REQUIRE(config.value(QStringLiteral("firstRunSeen")).toBool(false));
        REQUIRE_FALSE(config.value(QStringLiteral("soundEnabled")).toBool(true));
        REQUIRE_FALSE(config.value(QStringLiteral("motionEnabled")).toBool(true));
        REQUIRE(config.value(QStringLiteral("drawCount")).toInt(1) == 3);

        QSqlDatabase database = QSqlDatabase::database(QStringLiteral("xieqian_state"));
        REQUIRE(database.isOpen());
        {
            QSqlQuery query(database);
            REQUIRE(query.exec(QStringLiteral("SELECT COUNT(*) FROM roster")));
            REQUIRE(query.next());
            REQUIRE(query.value(0).toInt() == 4);
        }
        {
            QSqlQuery query(database);
            REQUIRE(query.exec(QStringLiteral(
                "SELECT total_pulls FROM genshin_pity WHERE id = 1")));
            REQUIRE(query.next());
            REQUIRE(query.value(0).toInt() == 1);
        }
    }
}

TEST_CASE("v4 database without required tables is not reported as ready storage",
          "[backend][startup][schema]")
{
    (void)testApplication();
    QTemporaryDir dir;
    REQUIRE(dir.isValid());
    ScopedDataDir scope(dir);
    const QString dbPath = dir.filePath(QStringLiteral("data.db"));

    // 只有 user_version=4、没有任何表的异常库：ensureSchema 不能当作已完成迁移。
    {
        const QString connection = QStringLiteral("xq_empty_v4_setup");
        {
            QSqlDatabase database = QSqlDatabase::addDatabase(QStringLiteral("QSQLITE"), connection);
            database.setDatabaseName(dbPath);
            REQUIRE(database.open());
            QSqlQuery query(database);
            REQUIRE(query.exec(QStringLiteral("PRAGMA user_version = 4")));
            database.close();
        }
        QSqlDatabase::removeDatabase(connection);
    }

    BackendBridge bridge;
    pumpEvents();
    REQUIRE_FALSE(bridge.storageReady());
    REQUIRE_FALSE(bridge.storageError().isEmpty());
    REQUIRE(bridge.rosterCount() == 0);
    REQUIRE(bridge.drawWinner().isEmpty());
    REQUIRE(bridge.pullGenshinSingle().isEmpty());
}
