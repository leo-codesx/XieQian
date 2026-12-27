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

#include <memory>

#include "backend_bridge.h"

namespace {

QCoreApplication &testApplication()
{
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

void createLegacyV2Database(const QString &path)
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
        REQUIRE(query.exec(QStringLiteral("PRAGMA user_version = 2")));
        database.close();
    }
    QSqlDatabase::removeDatabase(connection);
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
    REQUIRE(bridge.schemaVersion() == 3);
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
        REQUIRE(root.value(QStringLiteral("schemaVersion")).toInt() == 3);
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
    REQUIRE(bridge.schemaVersion() == 3);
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
