#include <catch2/catch_test_macros.hpp>

#include <QCoreApplication>
#include <QDateTime>
#include <QDir>
#include <QEventLoop>
#include <QFile>
#include <QSaveFile>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QSqlDatabase>
#include <QSqlError>
#include <QSqlQuery>
#include <QString>
#include <QStringList>
#include <QTemporaryDir>
#include <QTimer>
#include <QVariantList>
#include <QVariantMap>

#include <algorithm>

#include "backend_bridge.h"
#include "xieqian/core/draw/genshin_gacha.h"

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

QJsonObject readConfigFile(const QString &path)
{
    QFile file(path);
    if (!file.open(QIODevice::ReadOnly)) {
        return {};
    }
    return QJsonDocument::fromJson(file.readAll()).object();
}

QString featuredName()
{
    return QString::fromStdString(xieqian::core::GenshinGachaStrategy::featuredFiveStarName());
}

// 直接预置 genshin_pity 行（调用前必须已至少祈愿一次，且没有待落盘的 debounce 改动）。
void presetGenshinPity(int pity5, int pity4, bool guaranteed, int radiance, int totalPulls)
{
    QSqlDatabase database = QSqlDatabase::database(QStringLiteral("xieqian_state"));
    REQUIRE(database.isOpen());
    QSqlQuery update(database);
    REQUIRE(update.prepare(QStringLiteral(
        "UPDATE genshin_pity SET pity5 = ?, pity4 = ?, guaranteed_up = ?, radiance_counter = ?, "
        "total_pulls = ? WHERE id = 1")));
    update.bindValue(0, pity5);
    update.bindValue(1, pity4);
    update.bindValue(2, guaranteed ? 1 : 0);
    update.bindValue(3, radiance);
    update.bindValue(4, totalPulls);
    REQUIRE(update.exec());
    REQUIRE(update.numRowsAffected() == 1);
}

QVariantMap genshinPityRow()
{
    QVariantMap row;
    QSqlDatabase database = QSqlDatabase::database(QStringLiteral("xieqian_state"));
    if (!database.isOpen()) {
        return row;
    }
    QSqlQuery query(database);
    if (!query.exec(QStringLiteral(
            "SELECT pity5, pity4, guaranteed_up, radiance_counter, total_pulls "
            "FROM genshin_pity WHERE id = 1"))) {
        return row;
    }
    if (!query.next()) {
        return row;
    }
    row.insert(QStringLiteral("pity5"), query.value(0).toInt());
    row.insert(QStringLiteral("pity4"), query.value(1).toInt());
    row.insert(QStringLiteral("guaranteedUP"), query.value(2).toInt() != 0);
    row.insert(QStringLiteral("radianceCounter"), query.value(3).toInt());
    row.insert(QStringLiteral("totalPulls"), query.value(4).toInt());
    return row;
}

int tableRowCount(const QString &table)
{
    QSqlDatabase database = QSqlDatabase::database(QStringLiteral("xieqian_state"));
    if (!database.isOpen()) {
        return -1;
    }
    QSqlQuery query(database);
    if (!query.exec(QStringLiteral("SELECT COUNT(*) FROM %1").arg(table)) || !query.next()) {
        return -1;
    }
    return query.value(0).toInt();
}

}  // namespace

TEST_CASE("Genshin single pull persists state and history across restart", "[backend][genshin][persistence]")
{
    (void)testApplication();
    QTemporaryDir dir;
    REQUIRE(dir.isValid());
    ScopedDataDir scope(dir);

    QVariantMap pulledItem;
    {
        BackendBridge bridge;
        pumpEvents();
        REQUIRE(bridge.storageReady());
        REQUIRE(bridge.schemaVersion() == 4);

        // 默认值：启用祈愿、启用明光、自动画质、十连快速预览、演示开关关闭、保底全空。
        REQUIRE(bridge.genshinModeEnabled());
        REQUIRE(bridge.capturingRadianceEnabled());
        REQUIRE_FALSE(bridge.genshinDemoRadiance());
        REQUIRE(bridge.genshinQuality() == 0);
        REQUIRE_FALSE(bridge.genshinFullTenPull());
        REQUIRE(bridge.pity5() == 0);
        REQUIRE(bridge.pity4() == 0);
        REQUIRE_FALSE(bridge.guaranteedUP());
        REQUIRE(bridge.radianceCounter() == 0);
        REQUIRE(bridge.genshinPulls() == 0);
        REQUIRE(bridge.genshinHistory().isEmpty());

        int resultSignals = 0;
        int stateSignals = 0;
        int historySignals = 0;
        QObject::connect(&bridge, &BackendBridge::genshinResultReady, &bridge,
                         [&resultSignals](const QVariantList &) { ++resultSignals; });
        QObject::connect(&bridge, &BackendBridge::genshinStateChanged, &bridge,
                         [&stateSignals]() { ++stateSignals; });
        QObject::connect(&bridge, &BackendBridge::genshinHistoryChanged, &bridge,
                         [&historySignals]() { ++historySignals; });

        const QVariantList items = bridge.pullGenshinSingle();
        REQUIRE(items.size() == 1);
        pulledItem = items.first().toMap();
        // 结果元素字段严格按契约：name / rarity / isFeatured / isCapturingRadiance。
        REQUIRE(pulledItem.keys()
                == QStringList({QStringLiteral("isCapturingRadiance"), QStringLiteral("isFeatured"),
                                QStringLiteral("name"), QStringLiteral("rarity")}));
        REQUIRE_FALSE(pulledItem.value(QStringLiteral("name")).toString().isEmpty());
        const int rarity = pulledItem.value(QStringLiteral("rarity")).toInt();
        REQUIRE((rarity == 3 || rarity == 4 || rarity == 5));
        REQUIRE(resultSignals == 1);
        REQUIRE(stateSignals == 1);
        REQUIRE(historySignals == 1);
        REQUIRE(bridge.genshinPulls() == 1);

        // 抽后保底计数与本次稀有度一致。
        if (rarity == 5) {
            REQUIRE(bridge.pity5() == 0);
            REQUIRE(bridge.pity4() == 0);
        } else if (rarity == 4) {
            REQUIRE(bridge.pity5() == 1);
            REQUIRE(bridge.pity4() == 0);
        } else {
            REQUIRE(bridge.pity5() == 1);
            REQUIRE(bridge.pity4() == 1);
        }

        // 祈愿记录：字段严格按契约（5 个），时间格式 yyyy-MM-dd HH:mm:ss。
        const QVariantList history = bridge.genshinHistory();
        REQUIRE(history.size() == 1);
        const QVariantMap record = history.first().toMap();
        REQUIRE(record.keys()
                == QStringList({QStringLiteral("isCapturingRadiance"), QStringLiteral("isFeatured"),
                                QStringLiteral("name"), QStringLiteral("rarity"),
                                QStringLiteral("time")}));
        REQUIRE(record.value(QStringLiteral("name")).toString()
                == pulledItem.value(QStringLiteral("name")).toString());
        REQUIRE(record.value(QStringLiteral("rarity")).toInt() == rarity);
        REQUIRE(record.value(QStringLiteral("isFeatured")).toBool()
                == pulledItem.value(QStringLiteral("isFeatured")).toBool());
        REQUIRE(record.value(QStringLiteral("isCapturingRadiance")).toBool()
                == pulledItem.value(QStringLiteral("isCapturingRadiance")).toBool());
        const QString time = record.value(QStringLiteral("time")).toString();
        REQUIRE(time.size() == 19);
        REQUIRE(QDateTime::fromString(time, QStringLiteral("yyyy-MM-dd HH:mm:ss")).isValid());

        // 落库：genshin_pity + genshin_history；转盘 history 表不被写入。
        QSqlDatabase database = QSqlDatabase::database(QStringLiteral("xieqian_state"));
        REQUIRE(database.isOpen());
        {
            QSqlQuery query(database);
            REQUIRE(query.exec(QStringLiteral(
                "SELECT pity5, pity4, guaranteed_up, radiance_counter, total_pulls "
                "FROM genshin_pity WHERE id = 1")));
            REQUIRE(query.next());
            REQUIRE(query.value(0).toInt() == bridge.pity5());
            REQUIRE(query.value(1).toInt() == bridge.pity4());
            REQUIRE(query.value(2).toInt() == (bridge.guaranteedUP() ? 1 : 0));
            REQUIRE(query.value(3).toInt() == bridge.radianceCounter());
            REQUIRE(query.value(4).toInt() == bridge.genshinPulls());
        }
        {
            QSqlQuery query(database);
            REQUIRE(query.exec(QStringLiteral(
                "SELECT name, rarity, is_featured, is_capturing_radiance, created_at "
                "FROM genshin_history ORDER BY id DESC LIMIT 1")));
            REQUIRE(query.next());
            REQUIRE(query.value(0).toString() == pulledItem.value(QStringLiteral("name")).toString());
            REQUIRE(query.value(1).toInt() == rarity);
            REQUIRE(query.value(2).toInt()
                    == (pulledItem.value(QStringLiteral("isFeatured")).toBool() ? 1 : 0));
            REQUIRE(query.value(3).toInt()
                    == (pulledItem.value(QStringLiteral("isCapturingRadiance")).toBool() ? 1 : 0));
            REQUIRE(query.value(4).toString() == time);
        }
        REQUIRE(tableRowCount(QStringLiteral("history")) == 0);
        REQUIRE(tableRowCount(QStringLiteral("genshin_history")) == 1);
        pumpEvents();
    }

    // 重启：保底状态、累计次数与记录完整恢复。
    {
        BackendBridge bridge;
        pumpEvents();
        REQUIRE(bridge.storageReady());
        REQUIRE(bridge.genshinPulls() == 1);
        REQUIRE(bridge.genshinHistory().size() == 1);
        const QVariantMap record = bridge.genshinHistory().first().toMap();
        REQUIRE(record.value(QStringLiteral("name")).toString()
                == pulledItem.value(QStringLiteral("name")).toString());
        REQUIRE(record.value(QStringLiteral("rarity")).toInt()
                == pulledItem.value(QStringLiteral("rarity")).toInt());
        REQUIRE(record.value(QStringLiteral("isFeatured")).toBool()
                == pulledItem.value(QStringLiteral("isFeatured")).toBool());
        REQUIRE(record.value(QStringLiteral("isCapturingRadiance")).toBool()
                == pulledItem.value(QStringLiteral("isCapturingRadiance")).toBool());

        const QVariantMap row = genshinPityRow();
        REQUIRE_FALSE(row.isEmpty());
        REQUIRE(row.value(QStringLiteral("pity5")).toInt() == bridge.pity5());
        REQUIRE(row.value(QStringLiteral("pity4")).toInt() == bridge.pity4());
        REQUIRE(row.value(QStringLiteral("guaranteedUP")).toBool() == bridge.guaranteedUP());
        REQUIRE(row.value(QStringLiteral("radianceCounter")).toInt() == bridge.radianceCounter());
        REQUIRE(row.value(QStringLiteral("totalPulls")).toInt() == bridge.genshinPulls());
        REQUIRE(bridge.genshinModeEnabled());
        REQUIRE(bridge.capturingRadianceEnabled());
        REQUIRE_FALSE(bridge.genshinDemoRadiance());
        REQUIRE(bridge.genshinQuality() == 0);
        REQUIRE_FALSE(bridge.genshinFullTenPull());
    }
}

TEST_CASE("Genshin ten pull returns ordered items and history keeps the latest 100 reversed", "[backend][genshin][history]")
{
    (void)testApplication();
    QTemporaryDir dir;
    REQUIRE(dir.isValid());
    ScopedDataDir scope(dir);

    QVector<QVariantMap> allItems;
    QVariantList resultPayload;
    {
        BackendBridge bridge;
        pumpEvents();
        REQUIRE(bridge.storageReady());

        QObject::connect(&bridge, &BackendBridge::genshinResultReady, &bridge,
                         [&resultPayload](const QVariantList &items) { resultPayload = items; });

        const QVariantList ten = bridge.pullGenshinTen();
        REQUIRE(ten.size() == 10);
        REQUIRE(resultPayload.size() == 10);
        bool hasHighRarity = false;
        for (int i = 0; i < ten.size(); ++i) {
            const QVariantMap item = ten.at(i).toMap();
            REQUIRE(item.keys()
                    == QStringList({QStringLiteral("isCapturingRadiance"),
                                    QStringLiteral("isFeatured"), QStringLiteral("name"),
                                    QStringLiteral("rarity")}));
            REQUIRE_FALSE(item.value(QStringLiteral("name")).toString().isEmpty());
            REQUIRE(item.value(QStringLiteral("name")).toString()
                    == resultPayload.at(i).toMap().value(QStringLiteral("name")).toString());
            const int rarity = item.value(QStringLiteral("rarity")).toInt();
            REQUIRE((rarity == 3 || rarity == 4 || rarity == 5));
            if (rarity >= 4) {
                hasHighRarity = true;
            }
            if (rarity == 3 || rarity == 4) {
                REQUIRE_FALSE(item.value(QStringLiteral("isFeatured")).toBool());
                REQUIRE_FALSE(item.value(QStringLiteral("isCapturingRadiance")).toBool());
            }
            allItems.push_back(item);
        }
        // 从 fresh 状态起 10 抽内必有 4★ 或以上（5★ 先判并重置 4★ 保底，仍满足存在高稀有度）。
        REQUIRE(hasHighRarity);
        REQUIRE(bridge.genshinPulls() == 10);
        REQUIRE(bridge.genshinHistory().size() == 10);

        // 历史倒序：history[0] 是最后一抽，逐项与抽取结果反序一致。
        auto expectHistoryMatches = [&bridge, &allItems](int expectedCount) {
            const QVariantList history = bridge.genshinHistory();
            const int expectedSize = std::min(expectedCount, 100);
            REQUIRE(history.size() == expectedSize);
            const int total = static_cast<int>(allItems.size());
            for (int i = 0; i < expectedSize; ++i) {
                const QVariantMap record = history.at(i).toMap();
                const QVariantMap item = allItems.at(total - 1 - i);
                REQUIRE(record.value(QStringLiteral("name")).toString()
                        == item.value(QStringLiteral("name")).toString());
                REQUIRE(record.value(QStringLiteral("rarity")).toInt()
                        == item.value(QStringLiteral("rarity")).toInt());
                REQUIRE(record.value(QStringLiteral("isFeatured")).toBool()
                        == item.value(QStringLiteral("isFeatured")).toBool());
                REQUIRE(record.value(QStringLiteral("isCapturingRadiance")).toBool()
                        == item.value(QStringLiteral("isCapturingRadiance")).toBool());
                REQUIRE(record.value(QStringLiteral("time")).toString().size() == 19);
            }
        };
        expectHistoryMatches(10);

        // 再单抽 55 次 → 共 65 条，全部返回。
        for (int i = 0; i < 55; ++i) {
            const QVariantList one = bridge.pullGenshinSingle();
            REQUIRE(one.size() == 1);
            allItems.push_back(one.first().toMap());
        }
        REQUIRE(bridge.genshinPulls() == 65);
        expectHistoryMatches(65);

        // 再抽 50 次 → 共 115 条：接口只返回最近 100 条，DB 保留全部 115 条。
        for (int i = 0; i < 50; ++i) {
            const QVariantList one = bridge.pullGenshinSingle();
            REQUIRE(one.size() == 1);
            allItems.push_back(one.first().toMap());
        }
        REQUIRE(bridge.genshinPulls() == 115);
        expectHistoryMatches(115);
        REQUIRE(tableRowCount(QStringLiteral("genshin_history")) == 115);
        REQUIRE(tableRowCount(QStringLiteral("history")) == 0);
    }

    // 重启：最近 100 条与累计次数保持；转盘历史表仍为空。
    {
        BackendBridge bridge;
        pumpEvents();
        REQUIRE(bridge.storageReady());
        REQUIRE(bridge.genshinPulls() == 115);
        const QVariantList history = bridge.genshinHistory();
        REQUIRE(history.size() == 100);
        const int total = static_cast<int>(allItems.size());
        REQUIRE(total == 115);
        for (int i = 0; i < 100; ++i) {
            REQUIRE(history.at(i).toMap().value(QStringLiteral("name")).toString()
                    == allItems.at(total - 1 - i).value(QStringLiteral("name")).toString());
            REQUIRE(history.at(i).toMap().value(QStringLiteral("rarity")).toInt()
                    == allItems.at(total - 1 - i).value(QStringLiteral("rarity")).toInt());
        }
        REQUIRE(tableRowCount(QStringLiteral("history")) == 0);
    }
}

TEST_CASE("Genshin history retention keeps the latest 1000 rows", "[backend][genshin][history]")
{
    (void)testApplication();
    QTemporaryDir dir;
    REQUIRE(dir.isValid());
    ScopedDataDir scope(dir);

    BackendBridge bridge;
    pumpEvents();
    REQUIRE(bridge.storageReady());

    // 直接灌入 1005 条旧记录，再祈愿一次触发裁剪：保留最新 1000 条。
    QSqlDatabase database = QSqlDatabase::database(QStringLiteral("xieqian_state"));
    REQUIRE(database.isOpen());
    {
        QSqlQuery transaction(database);
        REQUIRE(transaction.exec(QStringLiteral("BEGIN IMMEDIATE")));
        QSqlQuery insert(database);
        REQUIRE(insert.prepare(QStringLiteral(
            "INSERT INTO genshin_history(created_at, name, rarity, is_featured, "
            "is_capturing_radiance, pity5, pity4) VALUES(?, ?, ?, ?, ?, ?, ?)")));
        for (int i = 0; i < 1005; ++i) {
            insert.bindValue(0, QStringLiteral("2026-01-01 00:00:00"));
            insert.bindValue(1, QStringLiteral("旧记录-%1").arg(i));
            insert.bindValue(2, 3);
            insert.bindValue(3, 0);
            insert.bindValue(4, 0);
            insert.bindValue(5, 0);
            insert.bindValue(6, 0);
            REQUIRE(insert.exec());
        }
        REQUIRE(transaction.exec(QStringLiteral("COMMIT")));
    }
    REQUIRE(tableRowCount(QStringLiteral("genshin_history")) == 1005);

    const QVariantList items = bridge.pullGenshinSingle();
    REQUIRE(items.size() == 1);
    REQUIRE(tableRowCount(QStringLiteral("genshin_history")) == 1000);
    {
        QSqlQuery oldest(database);
        REQUIRE(oldest.exec(QStringLiteral(
            "SELECT name FROM genshin_history ORDER BY id ASC LIMIT 1")));
        REQUIRE(oldest.next());
        // 1005 条旧行 + 本次 1 条 = 1006 条，裁剪后保留最新 1000 条：
        // 删除 0..5 共 6 条，最旧剩余记录为「旧记录-6」。
        REQUIRE(oldest.value(0).toString() == QStringLiteral("旧记录-6"));
        QSqlQuery newest(database);
        REQUIRE(newest.exec(QStringLiteral(
            "SELECT name FROM genshin_history ORDER BY id DESC LIMIT 1")));
        REQUIRE(newest.next());
        REQUIRE(newest.value(0).toString()
                == items.first().toMap().value(QStringLiteral("name")).toString());
    }
    // 内存只记录本次实际抽到的 1 条（直灌的旧行只在库中）。
    REQUIRE(bridge.genshinHistory().size() == 1);
}

TEST_CASE("Genshin settings persist to config.json with defaults and clamping", "[backend][genshin][settings]")
{
    (void)testApplication();
    QTemporaryDir dir;
    REQUIRE(dir.isValid());
    ScopedDataDir scope(dir);
    const QString configPath = dir.filePath(QStringLiteral("config.json"));

    {
        BackendBridge bridge;
        pumpEvents();
        REQUIRE(bridge.storageReady());
        int settingsSignals = 0;
        QObject::connect(&bridge, &BackendBridge::genshinSettingsChanged, &bridge,
                         [&settingsSignals]() { ++settingsSignals; });

        bridge.setGenshinModeEnabled(false);
        bridge.setCapturingRadianceEnabled(false);
        bridge.setGenshinQuality(2);
        bridge.setGenshinFullTenPull(true);
        bridge.setGenshinDemoRadiance(true);
        REQUIRE(settingsSignals == 5);
        REQUIRE_FALSE(bridge.genshinModeEnabled());
        REQUIRE_FALSE(bridge.capturingRadianceEnabled());
        REQUIRE(bridge.genshinQuality() == 2);
        REQUIRE(bridge.genshinFullTenPull());
        REQUIRE(bridge.genshinDemoRadiance());

        // 相同值不重复发信号。
        bridge.setGenshinModeEnabled(false);
        REQUIRE(settingsSignals == 5);

        // 质量夹到 0..3（0 自动 / 1 高 / 2 中 / 3 低）。
        bridge.setGenshinQuality(99);
        REQUIRE(bridge.genshinQuality() == 3);
        REQUIRE(settingsSignals == 6);
        bridge.setGenshinQuality(-5);
        REQUIRE(bridge.genshinQuality() == 0);
        REQUIRE(settingsSignals == 7);
        bridge.setGenshinQuality(2);
        REQUIRE(bridge.genshinQuality() == 2);
        REQUIRE(settingsSignals == 8);

        pumpEvents(350);  // 等 debounce 落盘
        const QJsonObject config = readConfigFile(configPath);
        REQUIRE(config.value(QStringLiteral("genshinModeEnabled")).toBool(true) == false);
        REQUIRE(config.value(QStringLiteral("capturingRadianceEnabled")).toBool(true) == false);
        REQUIRE(config.value(QStringLiteral("genshinQuality")).toInt(-1) == 2);
        REQUIRE(config.value(QStringLiteral("genshinFullTenPull")).toBool(false) == true);
        REQUIRE(config.value(QStringLiteral("genshinDemoRadiance")).toBool(false) == true);
    }

    // 重启：设置保持（演示标记未被消费时保持 true，直到一次成功祈愿）。
    {
        BackendBridge bridge;
        pumpEvents();
        REQUIRE(bridge.storageReady());
        REQUIRE_FALSE(bridge.genshinModeEnabled());
        REQUIRE_FALSE(bridge.capturingRadianceEnabled());
        REQUIRE(bridge.genshinQuality() == 2);
        REQUIRE(bridge.genshinFullTenPull());
        REQUIRE(bridge.genshinDemoRadiance());
        bridge.setGenshinDemoRadiance(false);
        pumpEvents(350);
        REQUIRE_FALSE(readConfigFile(configPath)
                          .value(QStringLiteral("genshinDemoRadiance"))
                          .toBool(true));
    }

    {
        BackendBridge bridge;
        pumpEvents();
        REQUIRE(bridge.storageReady());
        REQUIRE_FALSE(bridge.genshinDemoRadiance());
        REQUIRE_FALSE(bridge.genshinModeEnabled());
        REQUIRE_FALSE(bridge.capturingRadianceEnabled());
        REQUIRE(bridge.genshinQuality() == 2);
        REQUIRE(bridge.genshinFullTenPull());
    }
}

TEST_CASE("Genshin guaranteed UP and capturing radiance persist and are consumed at hard pity", "[backend][genshin][radiance][persistence]")
{
    (void)testApplication();
    QTemporaryDir dir;
    REQUIRE(dir.isValid());
    ScopedDataDir scope(dir);
    const QString featured = featuredName();

    // 阶段 1：先抽一次建行，再把 DB 预置为「大保底 + 垫 89 抽 + 连歪 2 次」。
    {
        BackendBridge bridge;
        pumpEvents();
        REQUIRE(bridge.storageReady());
        REQUIRE(bridge.pullGenshinSingle().size() == 1);
        presetGenshinPity(89, 4, true, 2, 50);
    }

    // 阶段 2：第 90 抽硬保底命中 5★；大保底必 UP、非明光，且不参与/不改变连歪计数（不 -1）。
    {
        BackendBridge bridge;
        pumpEvents();
        REQUIRE(bridge.storageReady());
        REQUIRE(bridge.pity5() == 89);
        REQUIRE(bridge.pity4() == 4);
        REQUIRE(bridge.guaranteedUP());
        REQUIRE(bridge.radianceCounter() == 2);
        REQUIRE(bridge.genshinPulls() == 50);

        const QVariantList items = bridge.pullGenshinSingle();
        REQUIRE(items.size() == 1);
        const QVariantMap item = items.first().toMap();
        REQUIRE(item.value(QStringLiteral("rarity")).toInt() == 5);
        REQUIRE(item.value(QStringLiteral("isFeatured")).toBool());
        REQUIRE_FALSE(item.value(QStringLiteral("isCapturingRadiance")).toBool());
        REQUIRE(item.value(QStringLiteral("name")).toString() == featured);
        REQUIRE(bridge.pity5() == 0);
        REQUIRE(bridge.pity4() == 0);
        REQUIRE_FALSE(bridge.guaranteedUP());
        REQUIRE(bridge.radianceCounter() == 2);
        REQUIRE(bridge.genshinPulls() == 51);

        const QVariantMap row = genshinPityRow();
        REQUIRE(row.value(QStringLiteral("pity5")).toInt() == 0);
        REQUIRE(row.value(QStringLiteral("pity4")).toInt() == 0);
        REQUIRE_FALSE(row.value(QStringLiteral("guaranteedUP")).toBool());
        REQUIRE(row.value(QStringLiteral("radianceCounter")).toInt() == 2);
        REQUIRE(row.value(QStringLiteral("totalPulls")).toInt() == 51);
        QSqlDatabase database = QSqlDatabase::database(QStringLiteral("xieqian_state"));
        {
            QSqlQuery query(database);
            REQUIRE(query.exec(QStringLiteral(
                "SELECT rarity, is_featured, is_capturing_radiance FROM genshin_history "
                "ORDER BY id DESC LIMIT 1")));
            REQUIRE(query.next());
            REQUIRE(query.value(0).toInt() == 5);
            REQUIRE(query.value(1).toInt() == 1);
            REQUIRE(query.value(2).toInt() == 0);
        }
        presetGenshinPity(89, 0, false, 3, 51);
    }

    // 阶段 3：连歪 3 次（c=3）时下一个非大保底 5★ 必触发捕获明光；触发后计数=1。
    {
        BackendBridge bridge;
        pumpEvents();
        REQUIRE(bridge.storageReady());
        REQUIRE(bridge.radianceCounter() == 3);
        REQUIRE_FALSE(bridge.guaranteedUP());
        const QVariantList items = bridge.pullGenshinSingle();
        REQUIRE(items.size() == 1);
        const QVariantMap item = items.first().toMap();
        REQUIRE(item.value(QStringLiteral("rarity")).toInt() == 5);
        REQUIRE(item.value(QStringLiteral("isFeatured")).toBool());
        REQUIRE(item.value(QStringLiteral("isCapturingRadiance")).toBool());
        REQUIRE(item.value(QStringLiteral("name")).toString() == featured);
        REQUIRE(bridge.pity5() == 0);
        REQUIRE(bridge.pity4() == 0);
        REQUIRE_FALSE(bridge.guaranteedUP());
        REQUIRE(bridge.radianceCounter() == 1);
        REQUIRE(bridge.genshinPulls() == 52);

        const QVariantMap row = genshinPityRow();
        REQUIRE(row.value(QStringLiteral("radianceCounter")).toInt() == 1);
        REQUIRE_FALSE(row.value(QStringLiteral("guaranteedUP")).toBool());
        QSqlDatabase database = QSqlDatabase::database(QStringLiteral("xieqian_state"));
        {
            QSqlQuery query(database);
            REQUIRE(query.exec(QStringLiteral(
                "SELECT is_featured, is_capturing_radiance FROM genshin_history "
                "ORDER BY id DESC LIMIT 1")));
            REQUIRE(query.next());
            REQUIRE(query.value(0).toInt() == 1);
            REQUIRE(query.value(1).toInt() == 1);
        }
        presetGenshinPity(89, 0, false, 2, 52);
    }

    // 阶段 4：连歪 2 次（c=2）时先掷 50% 明光骰；未触发再走 50/50。检查各分支状态不变量。
    int expectedRadiance = -1;
    bool expectedGuaranteed = false;
    {
        BackendBridge bridge;
        pumpEvents();
        REQUIRE(bridge.storageReady());
        REQUIRE(bridge.radianceCounter() == 2);
        REQUIRE_FALSE(bridge.guaranteedUP());
        const QVariantList items = bridge.pullGenshinSingle();
        REQUIRE(items.size() == 1);
        const QVariantMap item = items.first().toMap();
        REQUIRE(item.value(QStringLiteral("rarity")).toInt() == 5);
        const bool isFeatured = item.value(QStringLiteral("isFeatured")).toBool();
        const bool isCapturing = item.value(QStringLiteral("isCapturingRadiance")).toBool();
        // c=2 时真实 50% 明光骰 + 50/50 可能落入三种结果；这里断言各分支共同的不变量，
        // 且每条路径的断言数量一致（避免系统随机导致断言总数漂移；分支细节由 core 脚本化随机源覆盖）。
        REQUIRE((isFeatured || !isCapturing));        // 明光一定同时是 UP
        const int expectedCounter = isFeatured ? 1 : 3;  // 触发/50-50 胜 → c-1=1；50-50 负 → c+1=3
        const bool expectedGuaranteedNow = !isFeatured;  // 仅 50-50 负进入大保底
        REQUIRE(bridge.radianceCounter() == expectedCounter);
        REQUIRE(bridge.guaranteedUP() == expectedGuaranteedNow);
        const QString itemName = item.value(QStringLiteral("name")).toString();
        const auto &standardNames = xieqian::core::GenshinGachaStrategy::standardFiveStarNames();
        const bool standardName =
            std::any_of(standardNames.begin(), standardNames.end(),
                        [&itemName](const std::string &name) {
                            return itemName == QString::fromStdString(name);
                        });
        REQUIRE((isFeatured ? itemName == featured : standardName));
        REQUIRE(bridge.genshinPulls() == 53);
        const QVariantMap row = genshinPityRow();
        REQUIRE(row.value(QStringLiteral("radianceCounter")).toInt()
                == bridge.radianceCounter());
        REQUIRE(row.value(QStringLiteral("guaranteedUP")).toBool() == bridge.guaranteedUP());
        REQUIRE(row.value(QStringLiteral("totalPulls")).toInt() == 53);
        expectedRadiance = bridge.radianceCounter();
        expectedGuaranteed = bridge.guaranteedUP();
    }

    // 阶段 5：重启后读回阶段 4 的状态（明光计数器与大保底落库持久化）。
    {
        BackendBridge bridge;
        pumpEvents();
        REQUIRE(bridge.storageReady());
        REQUIRE(bridge.radianceCounter() == expectedRadiance);
        REQUIRE(bridge.guaranteedUP() == expectedGuaranteed);
        REQUIRE(bridge.genshinPulls() == 53);
        REQUIRE(bridge.genshinHistory().size() == 4);
    }
}

TEST_CASE("Genshin demo radiance forces the next pull and clears itself", "[backend][genshin][radiance][demo]")
{
    (void)testApplication();
    QTemporaryDir dir;
    REQUIRE(dir.isValid());
    ScopedDataDir scope(dir);
    const QString featured = featuredName();
    const QString configPath = dir.filePath(QStringLiteral("config.json"));

    {
        BackendBridge bridge;
        pumpEvents();
        REQUIRE(bridge.storageReady());
        REQUIRE_FALSE(bridge.genshinDemoRadiance());
        int settingsSignals = 0;
        QObject::connect(&bridge, &BackendBridge::genshinSettingsChanged, &bridge,
                         [&settingsSignals]() { ++settingsSignals; });

        bridge.setGenshinDemoRadiance(true);
        REQUIRE(bridge.genshinDemoRadiance());
        REQUIRE(settingsSignals == 1);

        // 单抽：强制 5★ UP + 明光（不依赖随机）；状态按 demo 规则落库。
        const QVariantList items = bridge.pullGenshinSingle();
        REQUIRE(items.size() == 1);
        const QVariantMap item = items.first().toMap();
        REQUIRE(item.value(QStringLiteral("rarity")).toInt() == 5);
        REQUIRE(item.value(QStringLiteral("isFeatured")).toBool());
        REQUIRE(item.value(QStringLiteral("isCapturingRadiance")).toBool());
        REQUIRE(item.value(QStringLiteral("name")).toString() == featured);
        // 成功后自动清回 false，并立即写 config.json。
        REQUIRE_FALSE(bridge.genshinDemoRadiance());
        REQUIRE(settingsSignals == 2);
        REQUIRE(bridge.pity5() == 0);
        REQUIRE(bridge.pity4() == 0);
        REQUIRE_FALSE(bridge.guaranteedUP());
        REQUIRE(bridge.radianceCounter() == 1);
        REQUIRE(bridge.genshinPulls() == 1);
        REQUIRE_FALSE(readConfigFile(configPath)
                          .value(QStringLiteral("genshinDemoRadiance"))
                          .toBool(true));
        const QVariantMap row = genshinPityRow();
        REQUIRE(row.value(QStringLiteral("radianceCounter")).toInt() == 1);
        REQUIRE(row.value(QStringLiteral("totalPulls")).toInt() == 1);

        // 演示只生效一次：下一抽恢复普通流程；此时 c=1 且非大保底，任何结果都不应带明光。
        const QVariantList normal = bridge.pullGenshinSingle();
        REQUIRE(normal.size() == 1);
        REQUIRE_FALSE(normal.first().toMap().value(QStringLiteral("isCapturingRadiance")).toBool());
        REQUIRE(bridge.genshinPulls() == 2);
        REQUIRE_FALSE(bridge.genshinDemoRadiance());
    }

    // 重启后不残留 true。
    {
        BackendBridge bridge;
        pumpEvents();
        REQUIRE(bridge.storageReady());
        REQUIRE_FALSE(bridge.genshinDemoRadiance());
        REQUIRE(bridge.genshinPulls() == 2);

        // 十连：仅第一抽强制明光，其余 9 抽正常（c=1 起，9 抽内不可能触发自然明光）。
        bridge.setGenshinDemoRadiance(true);
        const QVariantList ten = bridge.pullGenshinTen();
        REQUIRE(ten.size() == 10);
        const QVariantMap first = ten.first().toMap();
        REQUIRE(first.value(QStringLiteral("rarity")).toInt() == 5);
        REQUIRE(first.value(QStringLiteral("isFeatured")).toBool());
        REQUIRE(first.value(QStringLiteral("isCapturingRadiance")).toBool());
        REQUIRE(first.value(QStringLiteral("name")).toString() == featured);
        for (int i = 1; i < ten.size(); ++i) {
            REQUIRE_FALSE(ten.at(i).toMap().value(QStringLiteral("isCapturingRadiance")).toBool());
        }
        REQUIRE_FALSE(bridge.genshinDemoRadiance());
        REQUIRE(bridge.genshinPulls() == 12);
        const QVariantList history = bridge.genshinHistory();
        REQUIRE(history.size() == 12);
        // 记录按时间倒序：十连内第 10 抽排在最前，强制明光的第 1 抽排在十连区块末尾（index 9）。
        // 其余 9 条（含更早的 2 条单抽）都不带明光。
        const QVariantMap forced = history.at(9).toMap();
        REQUIRE(forced.value(QStringLiteral("isCapturingRadiance")).toBool());
        REQUIRE(forced.value(QStringLiteral("rarity")).toInt() == 5);
        REQUIRE(forced.value(QStringLiteral("name")).toString() == featured);
        // 十连区块内第 1 抽之后的 9 条（倒序即 index 0..8）都不带明光；
        // index 11 是更早那次演示单抽，保留其明光标记。
        for (int i = 0; i <= 8; ++i) {
            REQUIRE_FALSE(history.at(i).toMap().value(QStringLiteral("isCapturingRadiance")).toBool());
        }
    }
}

TEST_CASE("Genshin pull failure rolls back memory state and keeps demo flag", "[backend][genshin][transaction]")
{
    (void)testApplication();
    QTemporaryDir dir;
    REQUIRE(dir.isValid());
    ScopedDataDir scope(dir);

    BackendBridge bridge;
    pumpEvents();
    REQUIRE(bridge.storageReady());

    // 基线：先抽一次建立 genshin_pity 行与一条记录。
    const QVariantList baseline = bridge.pullGenshinSingle();
    REQUIRE(baseline.size() == 1);
    const QVariantList baselineHistory = bridge.genshinHistory();
    REQUIRE(baselineHistory.size() == 1);
    const int basePulls = bridge.genshinPulls();
    const int basePity5 = bridge.pity5();
    const int basePity4 = bridge.pity4();
    const bool baseGuaranteed = bridge.guaranteedUP();
    const int baseRadiance = bridge.radianceCounter();
    REQUIRE(basePulls == 1);

    int failures = 0;
    QString failureReason;
    int stateSignals = 0;
    int historySignals = 0;
    QObject::connect(&bridge, &BackendBridge::storageWriteFailed, &bridge,
                     [&failures, &failureReason](const QString &reason) {
                         ++failures;
                         failureReason = reason;
                     });
    QObject::connect(&bridge, &BackendBridge::genshinStateChanged, &bridge,
                     [&stateSignals]() { ++stateSignals; });
    QObject::connect(&bridge, &BackendBridge::genshinHistoryChanged, &bridge,
                     [&historySignals]() { ++historySignals; });

    // 破坏祈愿记录表：祈愿事务在写 genshin_history 时失败 → 整个事务回滚。
    bridge.setGenshinDemoRadiance(true);
    QSqlDatabase database = QSqlDatabase::database(QStringLiteral("xieqian_state"));
    REQUIRE(database.isOpen());
    {
        QSqlQuery drop(database);
        REQUIRE(drop.exec(QStringLiteral("DROP TABLE genshin_history")));
    }

    const QVariantList failed = bridge.pullGenshinSingle();
    REQUIRE(failed.isEmpty());
    REQUIRE(failures == 1);
    REQUIRE_FALSE(failureReason.isEmpty());
    REQUIRE(stateSignals == 0);
    REQUIRE(historySignals == 0);
    // 内存状态完全回滚：保底/累计/记录不变，demo 标记保留（失败不消耗）。
    REQUIRE(bridge.genshinPulls() == basePulls);
    REQUIRE(bridge.pity5() == basePity5);
    REQUIRE(bridge.pity4() == basePity4);
    REQUIRE(bridge.guaranteedUP() == baseGuaranteed);
    REQUIRE(bridge.radianceCounter() == baseRadiance);
    REQUIRE(bridge.genshinHistory().size() == baselineHistory.size());
    for (int i = 0; i < baselineHistory.size(); ++i) {
        REQUIRE(bridge.genshinHistory().at(i).toMap().value(QStringLiteral("name")).toString()
                == baselineHistory.at(i).toMap().value(QStringLiteral("name")).toString());
    }
    REQUIRE(bridge.genshinDemoRadiance());
    REQUIRE_FALSE(bridge.storageError().isEmpty());
    // DB：genshin_pity 也被事务回滚到基线（不会出现“保底推进但记录未写”的半套状态）。
    const QVariantMap row = genshinPityRow();
    REQUIRE_FALSE(row.isEmpty());
    REQUIRE(row.value(QStringLiteral("pity5")).toInt() == basePity5);
    REQUIRE(row.value(QStringLiteral("pity4")).toInt() == basePity4);
    REQUIRE(row.value(QStringLiteral("guaranteedUP")).toBool() == baseGuaranteed);
    REQUIRE(row.value(QStringLiteral("radianceCounter")).toInt() == baseRadiance);
    REQUIRE(row.value(QStringLiteral("totalPulls")).toInt() == basePulls);
}

TEST_CASE("Genshin pull without storage keeps results in memory and reports storageWriteFailed", "[backend][genshin][transaction]")
{
    (void)testApplication();
    QTemporaryDir dir;
    REQUIRE(dir.isValid());
    ScopedDataDir scope(dir);

    BackendBridge bridge;
    pumpEvents();
    REQUIRE(bridge.storageReady());

    int failures = 0;
    QString failureReason;
    QObject::connect(&bridge, &BackendBridge::storageWriteFailed, &bridge,
                     [&failures, &failureReason](const QString &reason) {
                         ++failures;
                         failureReason = reason;
                     });

    // 关闭 bridge 正在使用的 QSQLITE 连接，模拟存储不可用（内存模式）。
    {
        QSqlDatabase database = QSqlDatabase::database(QStringLiteral("xieqian_state"));
        REQUIRE(database.isOpen());
        database.close();
        REQUIRE_FALSE(database.isOpen());
    }

    const QVariantList ten = bridge.pullGenshinTen();
    REQUIRE(ten.size() == 10);
    REQUIRE(failures == 1);
    REQUIRE(failureReason == QStringLiteral("数据存储不可用，本次祈愿结果只保留在内存中"));
    REQUIRE(bridge.genshinPulls() == 10);
    REQUIRE(bridge.genshinHistory().size() == 10);

    // 内存保底与十连结果一致（5★ 双清；4★ 清 pity4；3★ 继续累计）。
    int expectedPity5 = 0;
    int expectedPity4 = 0;
    for (const QVariant &value : ten) {
        const int rarity = value.toMap().value(QStringLiteral("rarity")).toInt();
        const int candidate5 = expectedPity5 + 1;
        const int candidate4 = expectedPity4 + 1;
        if (rarity == 5) {
            expectedPity5 = 0;
            expectedPity4 = 0;
        } else if (rarity == 4) {
            expectedPity5 = candidate5;
            expectedPity4 = 0;
        } else {
            expectedPity5 = candidate5;
            expectedPity4 = candidate4;
        }
    }
    REQUIRE(bridge.pity5() == expectedPity5);
    REQUIRE(bridge.pity4() == expectedPity4);

    // 存储不可用时 demo 仍生效，并在成功后清除（config.json 可写）。
    bridge.setGenshinDemoRadiance(true);
    const QVariantList demo = bridge.pullGenshinSingle();
    REQUIRE(demo.size() == 1);
    REQUIRE(demo.first().toMap().value(QStringLiteral("rarity")).toInt() == 5);
    REQUIRE(demo.first().toMap().value(QStringLiteral("isCapturingRadiance")).toBool());
    REQUIRE_FALSE(bridge.genshinDemoRadiance());
    REQUIRE(failures == 2);
    REQUIRE(bridge.genshinHistory().size() == 11);
    REQUIRE(bridge.genshinPulls() == 11);
    REQUIRE(bridge.pity5() == 0);
    REQUIRE(bridge.pity4() == 0);
    REQUIRE(bridge.radianceCounter() == 1);
}

TEST_CASE("resetGenshinPity clears counters but keeps total pulls and history", "[backend][genshin][reset]")
{
    (void)testApplication();
    QTemporaryDir dir;
    REQUIRE(dir.isValid());
    ScopedDataDir scope(dir);

    {
        BackendBridge bridge;
        pumpEvents();
        REQUIRE(bridge.storageReady());
        REQUIRE(bridge.pullGenshinSingle().size() == 1);
        REQUIRE(bridge.pullGenshinTen().size() == 10);
        presetGenshinPity(33, 2, true, 3, 11);
    }

    {
        BackendBridge bridge;
        pumpEvents();
        REQUIRE(bridge.storageReady());
        REQUIRE(bridge.pity5() == 33);
        REQUIRE(bridge.pity4() == 2);
        REQUIRE(bridge.guaranteedUP());
        REQUIRE(bridge.radianceCounter() == 3);
        REQUIRE(bridge.genshinPulls() == 11);
        REQUIRE(bridge.genshinHistory().size() == 11);

        int stateSignals = 0;
        int historySignals = 0;
        QObject::connect(&bridge, &BackendBridge::genshinStateChanged, &bridge,
                         [&stateSignals]() { ++stateSignals; });
        QObject::connect(&bridge, &BackendBridge::genshinHistoryChanged, &bridge,
                         [&historySignals]() { ++historySignals; });

        bridge.resetGenshinPity();
        REQUIRE(stateSignals == 1);
        REQUIRE(historySignals == 0);
        REQUIRE(bridge.pity5() == 0);
        REQUIRE(bridge.pity4() == 0);
        REQUIRE_FALSE(bridge.guaranteedUP());
        REQUIRE(bridge.radianceCounter() == 0);
        REQUIRE(bridge.genshinPulls() == 11);  // totalPulls 保留累计
        REQUIRE(bridge.genshinHistory().size() == 11);  // 记录保留

        // 立即写库：DB 行同步清零，记录仍在。
        const QVariantMap row = genshinPityRow();
        REQUIRE(row.value(QStringLiteral("pity5")).toInt() == 0);
        REQUIRE(row.value(QStringLiteral("pity4")).toInt() == 0);
        REQUIRE_FALSE(row.value(QStringLiteral("guaranteedUP")).toBool());
        REQUIRE(row.value(QStringLiteral("radianceCounter")).toInt() == 0);
        REQUIRE(row.value(QStringLiteral("totalPulls")).toInt() == 11);
        REQUIRE(tableRowCount(QStringLiteral("genshin_history")) == 11);
    }

    // 重启后重置结果仍生效；之后可以继续正常祈愿，累计次数继续累加。
    {
        BackendBridge bridge;
        pumpEvents();
        REQUIRE(bridge.storageReady());
        REQUIRE(bridge.pity5() == 0);
        REQUIRE(bridge.pity4() == 0);
        REQUIRE_FALSE(bridge.guaranteedUP());
        REQUIRE(bridge.radianceCounter() == 0);
        REQUIRE(bridge.genshinPulls() == 11);
        REQUIRE(bridge.genshinHistory().size() == 11);
        const QVariantList items = bridge.pullGenshinSingle();
        REQUIRE(items.size() == 1);
        REQUIRE(bridge.genshinPulls() == 12);
        REQUIRE(bridge.genshinHistory().size() == 12);
    }
}

TEST_CASE("clearGenshinHistory clears records but keeps pity state", "[backend][genshin][history]")
{
    (void)testApplication();
    QTemporaryDir dir;
    REQUIRE(dir.isValid());
    ScopedDataDir scope(dir);

    int pity5Before = 0;
    int pity4Before = 0;
    bool guaranteedBefore = false;
    int radianceBefore = 0;
    {
        BackendBridge bridge;
        pumpEvents();
        REQUIRE(bridge.storageReady());
        REQUIRE(bridge.pullGenshinTen().size() == 10);
        pity5Before = bridge.pity5();
        pity4Before = bridge.pity4();
        guaranteedBefore = bridge.guaranteedUP();
        radianceBefore = bridge.radianceCounter();

        int historySignals = 0;
        int stateSignals = 0;
        QObject::connect(&bridge, &BackendBridge::genshinHistoryChanged, &bridge,
                         [&historySignals]() { ++historySignals; });
        QObject::connect(&bridge, &BackendBridge::genshinStateChanged, &bridge,
                         [&stateSignals]() { ++stateSignals; });

        bridge.clearGenshinHistory();
        REQUIRE(historySignals == 1);
        REQUIRE(stateSignals == 0);
        REQUIRE(bridge.genshinHistory().isEmpty());
        REQUIRE(bridge.genshinPulls() == 10);
        REQUIRE(bridge.pity5() == pity5Before);
        REQUIRE(bridge.pity4() == pity4Before);
        REQUIRE(bridge.guaranteedUP() == guaranteedBefore);
        REQUIRE(bridge.radianceCounter() == radianceBefore);
        // 空态再清空不重复发信号。
        bridge.clearGenshinHistory();
        REQUIRE(historySignals == 1);

        pumpEvents(350);  // 等 debounce 重写：删除 genshin_history 行
        REQUIRE(tableRowCount(QStringLiteral("genshin_history")) == 0);
        REQUIRE(tableRowCount(QStringLiteral("history")) == 0);
        const QVariantMap row = genshinPityRow();
        REQUIRE(row.value(QStringLiteral("pity5")).toInt() == pity5Before);
        REQUIRE(row.value(QStringLiteral("totalPulls")).toInt() == 10);
    }

    // 重启后记录仍为空，保底状态保留。
    {
        BackendBridge bridge;
        pumpEvents();
        REQUIRE(bridge.storageReady());
        REQUIRE(bridge.genshinHistory().isEmpty());
        REQUIRE(bridge.genshinPulls() == 10);
        REQUIRE(bridge.pity5() == pity5Before);
        REQUIRE(bridge.pity4() == pity4Before);
        REQUIRE(bridge.guaranteedUP() == guaranteedBefore);
        REQUIRE(bridge.radianceCounter() == radianceBefore);
    }
}

TEST_CASE("JSON backup restores genshin pity, history and settings", "[backend][genshin][backup]")
{
    (void)testApplication();
    QTemporaryDir sourceDir;
    QTemporaryDir targetDir;
    REQUIRE(sourceDir.isValid());
    REQUIRE(targetDir.isValid());
    const QString backupPath = sourceDir.filePath(QStringLiteral("xieqian-genshin-backup.json"));

    QVariantList sourceHistory;
    QVariantMap sourceFirst;
    QVariantMap sourceLast;
    {
        ScopedDataDir scope(sourceDir);
        BackendBridge bridge;
        pumpEvents();
        REQUIRE(bridge.storageReady());
        bridge.setCapturingRadianceEnabled(false);
        bridge.setGenshinQuality(1);
        bridge.setGenshinFullTenPull(true);
        pumpEvents(350);  // 等设置 debounce 落盘，后续预置状态不会被旧内存值覆盖
        REQUIRE(bridge.pullGenshinSingle().size() == 1);
        REQUIRE(bridge.pullGenshinTen().size() == 10);
        presetGenshinPity(89, 3, true, 2, 77);
    }

    // 重新打开：读回预置的保底/累计状态与 11 条记录，再导出备份。
    {
        ScopedDataDir scope(sourceDir);
        BackendBridge bridge;
        pumpEvents();
        REQUIRE(bridge.storageReady());
        REQUIRE(bridge.pity5() == 89);
        REQUIRE(bridge.pity4() == 3);
        REQUIRE(bridge.guaranteedUP());
        REQUIRE(bridge.radianceCounter() == 2);
        REQUIRE(bridge.genshinPulls() == 77);
        REQUIRE_FALSE(bridge.capturingRadianceEnabled());
        REQUIRE(bridge.genshinQuality() == 1);
        REQUIRE(bridge.genshinFullTenPull());
        sourceHistory = bridge.genshinHistory();
        REQUIRE(sourceHistory.size() == 11);
        sourceFirst = sourceHistory.first().toMap();
        sourceLast = sourceHistory.last().toMap();
        REQUIRE(bridge.exportData(backupPath));
    }

    // 备份内容：genshinPity / genshinHistory / 祈愿设置；转盘 history 为空。
    {
        QFile file(backupPath);
        REQUIRE(file.open(QIODevice::ReadOnly));
        const QJsonDocument document = QJsonDocument::fromJson(file.readAll());
        REQUIRE(document.isObject());
        const QJsonObject root = document.object();
        REQUIRE(root.value(QStringLiteral("schemaVersion")).toInt() == 4);
        const QJsonObject pity = root.value(QStringLiteral("genshinPity")).toObject();
        REQUIRE(pity.value(QStringLiteral("pity5")).toInt() == 89);
        REQUIRE(pity.value(QStringLiteral("pity4")).toInt() == 3);
        REQUIRE(pity.value(QStringLiteral("guaranteedUP")).toBool());
        REQUIRE(pity.value(QStringLiteral("radianceCounter")).toInt() == 2);
        REQUIRE(pity.value(QStringLiteral("totalPulls")).toInt() == 77);
        const QJsonArray genshinHistory = root.value(QStringLiteral("genshinHistory")).toArray();
        REQUIRE(genshinHistory.size() == 11);
        const QJsonObject firstRecord = genshinHistory.first().toObject();
        REQUIRE(firstRecord.contains(QStringLiteral("name")));
        REQUIRE(firstRecord.contains(QStringLiteral("rarity")));
        REQUIRE(firstRecord.contains(QStringLiteral("isFeatured")));
        REQUIRE(firstRecord.contains(QStringLiteral("isCapturingRadiance")));
        REQUIRE(firstRecord.contains(QStringLiteral("time")));
        REQUIRE(root.value(QStringLiteral("genshinModeEnabled")).toBool(false));
        REQUIRE_FALSE(root.value(QStringLiteral("capturingRadianceEnabled")).toBool(true));
        REQUIRE(root.value(QStringLiteral("genshinQuality")).toInt() == 1);
        REQUIRE(root.value(QStringLiteral("genshinFullTenPull")).toBool());
        REQUIRE_FALSE(root.value(QStringLiteral("genshinDemoRadiance")).toBool(true));
        REQUIRE(root.value(QStringLiteral("history")).toArray().isEmpty());
        REQUIRE(root.value(QStringLiteral("roundState")).toArray().isEmpty());
    }

    // 恢复到新目录：保底/累计/记录/设置完整恢复，并可继续按大保底抽卡。
    {
        ScopedDataDir scope(targetDir);
        BackendBridge bridge;
        pumpEvents();
        REQUIRE(bridge.storageReady());
        REQUIRE(bridge.importData(backupPath));
        REQUIRE(bridge.pity5() == 89);
        REQUIRE(bridge.pity4() == 3);
        REQUIRE(bridge.guaranteedUP());
        REQUIRE(bridge.radianceCounter() == 2);
        REQUIRE(bridge.genshinPulls() == 77);
        REQUIRE_FALSE(bridge.capturingRadianceEnabled());
        REQUIRE(bridge.genshinQuality() == 1);
        REQUIRE(bridge.genshinFullTenPull());
        REQUIRE(bridge.genshinModeEnabled());
        REQUIRE_FALSE(bridge.genshinDemoRadiance());
        const QVariantList history = bridge.genshinHistory();
        REQUIRE(history.size() == 11);
        REQUIRE(history.first().toMap().value(QStringLiteral("name")).toString()
                == sourceFirst.value(QStringLiteral("name")).toString());
        REQUIRE(history.first().toMap().value(QStringLiteral("rarity")).toInt()
                == sourceFirst.value(QStringLiteral("rarity")).toInt());
        REQUIRE(history.first().toMap().value(QStringLiteral("time")).toString()
                == sourceFirst.value(QStringLiteral("time")).toString());
        REQUIRE(history.last().toMap().value(QStringLiteral("name")).toString()
                == sourceLast.value(QStringLiteral("name")).toString());
        REQUIRE(history.last().toMap().value(QStringLiteral("time")).toString()
                == sourceLast.value(QStringLiteral("time")).toString());

        const QVariantMap row = genshinPityRow();
        REQUIRE(row.value(QStringLiteral("pity5")).toInt() == 89);
        REQUIRE(row.value(QStringLiteral("pity4")).toInt() == 3);
        REQUIRE(row.value(QStringLiteral("guaranteedUP")).toBool());
        REQUIRE(row.value(QStringLiteral("radianceCounter")).toInt() == 2);
        REQUIRE(row.value(QStringLiteral("totalPulls")).toInt() == 77);
        REQUIRE(tableRowCount(QStringLiteral("genshin_history")) == 11);
        REQUIRE(tableRowCount(QStringLiteral("history")) == 0);

        // 恢复后立即按恢复的大保底状态继续：垫 89 抽 + 大保底 → 必为 UP 5★ 且非明光。
        const QVariantList items = bridge.pullGenshinSingle();
        REQUIRE(items.size() == 1);
        const QVariantMap item = items.first().toMap();
        REQUIRE(item.value(QStringLiteral("rarity")).toInt() == 5);
        REQUIRE(item.value(QStringLiteral("isFeatured")).toBool());
        REQUIRE_FALSE(item.value(QStringLiteral("isCapturingRadiance")).toBool());
        REQUIRE(bridge.genshinPulls() == 78);
        REQUIRE(bridge.pity5() == 0);
        REQUIRE(bridge.radianceCounter() == 2);
        REQUIRE_FALSE(bridge.guaranteedUP());
    }

    // 恢复后的目录重启：状态与设置保持。
    {
        ScopedDataDir scope(targetDir);
        BackendBridge bridge;
        pumpEvents();
        REQUIRE(bridge.storageReady());
        REQUIRE(bridge.genshinPulls() == 78);
        REQUIRE(bridge.pity5() == 0);
        REQUIRE_FALSE(bridge.guaranteedUP());
        REQUIRE(bridge.radianceCounter() == 2);
        REQUIRE(bridge.genshinHistory().size() == 12);
        REQUIRE_FALSE(bridge.capturingRadianceEnabled());
        REQUIRE(bridge.genshinQuality() == 1);
        REQUIRE(bridge.genshinFullTenPull());
    }
}

TEST_CASE("SQLite backup restores genshin tables and pity state", "[backend][genshin][backup]")
{
    (void)testApplication();
    QTemporaryDir sourceDir;
    QTemporaryDir targetDir;
    REQUIRE(sourceDir.isValid());
    REQUIRE(targetDir.isValid());
    const QString sqliteBackup = sourceDir.filePath(QStringLiteral("xieqian-sqlite-backup.db"));

    {
        ScopedDataDir scope(sourceDir);
        BackendBridge bridge;
        pumpEvents();
        REQUIRE(bridge.storageReady());
        REQUIRE(bridge.pullGenshinSingle().size() == 1);
        REQUIRE(bridge.pullGenshinTen().size() == 10);
        presetGenshinPity(17, 5, false, 3, 55);
        // 预置后没有待落盘改动；合并 WAL 再关闭，得到包含全部数据的单文件备份。
        QSqlDatabase database = QSqlDatabase::database(QStringLiteral("xieqian_state"));
        QSqlQuery checkpoint(database);
        REQUIRE(checkpoint.exec(QStringLiteral("PRAGMA wal_checkpoint(TRUNCATE)")));
    }
    REQUIRE(QFile::copy(sourceDir.filePath(QStringLiteral("data.db")), sqliteBackup));

    int afterPity5 = -1;
    int afterPity4 = -1;
    bool afterGuaranteed = false;
    int afterRadiance = -1;
    {
        ScopedDataDir scope(targetDir);
        BackendBridge bridge;
        pumpEvents();
        REQUIRE(bridge.storageReady());
        // SQLite 备份只恢复业务数据；本机设置不被覆盖（验证设置仍在恢复后生效）。
        bridge.setGenshinQuality(2);
        bridge.setCapturingRadianceEnabled(false);
        pumpEvents(350);

        REQUIRE(bridge.importData(sqliteBackup));
        REQUIRE(bridge.pity5() == 17);
        REQUIRE(bridge.pity4() == 5);
        REQUIRE_FALSE(bridge.guaranteedUP());
        REQUIRE(bridge.radianceCounter() == 3);
        REQUIRE(bridge.genshinPulls() == 55);
        REQUIRE(bridge.genshinHistory().size() == 11);
        REQUIRE(bridge.genshinQuality() == 2);
        REQUIRE_FALSE(bridge.capturingRadianceEnabled());
        REQUIRE(bridge.genshinModeEnabled());
        const QVariantMap row = genshinPityRow();
        REQUIRE(row.value(QStringLiteral("pity5")).toInt() == 17);
        REQUIRE(row.value(QStringLiteral("pity4")).toInt() == 5);
        REQUIRE_FALSE(row.value(QStringLiteral("guaranteedUP")).toBool());
        REQUIRE(row.value(QStringLiteral("radianceCounter")).toInt() == 3);
        REQUIRE(row.value(QStringLiteral("totalPulls")).toInt() == 55);
        REQUIRE(tableRowCount(QStringLiteral("genshin_history")) == 11);
        REQUIRE(tableRowCount(QStringLiteral("history")) == 0);

        // 恢复后继续祈愿：记录追加入库，累计次数继续累加。
        const QVariantList items = bridge.pullGenshinSingle();
        REQUIRE(items.size() == 1);
        REQUIRE(bridge.genshinPulls() == 56);
        REQUIRE(bridge.genshinHistory().size() == 12);
        REQUIRE(tableRowCount(QStringLiteral("genshin_history")) == 12);
        afterPity5 = bridge.pity5();
        afterPity4 = bridge.pity4();
        afterGuaranteed = bridge.guaranteedUP();
        afterRadiance = bridge.radianceCounter();
    }

    // 重启：SQLite 恢复后的状态保持。
    {
        ScopedDataDir scope(targetDir);
        BackendBridge bridge;
        pumpEvents();
        REQUIRE(bridge.storageReady());
        REQUIRE(bridge.genshinPulls() == 56);
        REQUIRE(bridge.genshinHistory().size() == 12);
        REQUIRE(bridge.pity5() == afterPity5);
        REQUIRE(bridge.pity4() == afterPity4);
        REQUIRE(bridge.guaranteedUP() == afterGuaranteed);
        REQUIRE(bridge.radianceCounter() == afterRadiance);
        REQUIRE(bridge.genshinQuality() == 2);
        REQUIRE_FALSE(bridge.capturingRadianceEnabled());
    }
}

TEST_CASE("JSON backup from V1.2.8 restores default genshin state", "[backend][genshin][backup][migration]")
{
    (void)testApplication();
    QTemporaryDir sourceDir;
    QTemporaryDir targetDir;
    REQUIRE(sourceDir.isValid());
    REQUIRE(targetDir.isValid());
    const QString backupPath = sourceDir.filePath(QStringLiteral("xieqian-v128-backup.json"));

    // 手写一份 V1.2.8 格式备份（没有 genshinPity / genshinHistory / 祈愿设置键）。
    QJsonObject root;
    root.insert(QStringLiteral("schemaVersion"), 3);
    {
        QJsonObject entry;
        entry.insert(QStringLiteral("name"), QStringLiteral("旧同学"));
        entry.insert(QStringLiteral("studentId"), QStringLiteral("S1"));
        entry.insert(QStringLiteral("weightMilli"), 1000);
        entry.insert(QStringLiteral("weight"), 1.0);
        entry.insert(QStringLiteral("enabled"), true);
        root.insert(QStringLiteral("roster"), QJsonArray{entry});
    }
    {
        QJsonObject entry;
        entry.insert(QStringLiteral("name"), QStringLiteral("旧同学"));
        entry.insert(QStringLiteral("time"), QStringLiteral("2026-01-01 08:00:00"));
        root.insert(QStringLiteral("history"), QJsonArray{entry});
    }
    root.insert(QStringLiteral("roundState"), QJsonArray());
    root.insert(QStringLiteral("customWheels"), QJsonArray());
    root.insert(QStringLiteral("soundEnabled"), true);
    root.insert(QStringLiteral("motionEnabled"), true);
    root.insert(QStringLiteral("drawCount"), 1);
    root.insert(QStringLiteral("drawStrategy"), 0);
    root.insert(QStringLiteral("firstRunSeen"), true);
    {
        QSaveFile file(backupPath);
        REQUIRE(file.open(QIODevice::WriteOnly));
        const QByteArray payload = QJsonDocument(root).toJson(QJsonDocument::Indented);
        REQUIRE(file.write(payload) == payload.size());
        REQUIRE(file.commit());
    }

    {
        ScopedDataDir scope(targetDir);
        BackendBridge bridge;
        pumpEvents();
        REQUIRE(bridge.storageReady());
        REQUIRE(bridge.importData(backupPath));
        REQUIRE(bridge.rosterCount() == 1);
        REQUIRE(bridge.getHistory().size() == 1);

        // 祈愿字段缺省 → 默认值，不报错、状态干净、表已建好。
        REQUIRE(bridge.genshinModeEnabled());
        REQUIRE(bridge.capturingRadianceEnabled());
        REQUIRE_FALSE(bridge.genshinDemoRadiance());
        REQUIRE(bridge.genshinQuality() == 0);
        REQUIRE_FALSE(bridge.genshinFullTenPull());
        REQUIRE(bridge.pity5() == 0);
        REQUIRE(bridge.pity4() == 0);
        REQUIRE_FALSE(bridge.guaranteedUP());
        REQUIRE(bridge.radianceCounter() == 0);
        REQUIRE(bridge.genshinPulls() == 0);
        REQUIRE(bridge.genshinHistory().isEmpty());
        REQUIRE(tableRowCount(QStringLiteral("genshin_history")) == 0);

        REQUIRE(bridge.pullGenshinSingle().size() == 1);
        REQUIRE(bridge.genshinPulls() == 1);
        REQUIRE(bridge.genshinHistory().size() == 1);
        REQUIRE(tableRowCount(QStringLiteral("history")) == 1);
    }
}
