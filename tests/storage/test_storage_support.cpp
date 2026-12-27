#include <catch2/catch_test_macros.hpp>

#include <QCoreApplication>
#include <QSqlDatabase>
#include <QSqlError>
#include <QSqlQuery>
#include <QString>
#include <QTemporaryDir>
#include <QUuid>

#include <stdexcept>

#include "storage_support.h"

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

bool sqlDriverReady()
{
    (void)testApplication();
    return QSqlDatabase::isDriverAvailable(QStringLiteral("QSQLITE"));
}

QString uniqueConnection(const QString &prefix)
{
    return QStringLiteral("%1_%2").arg(prefix, QUuid::createUuid().toString(QUuid::WithoutBraces));
}

// 每个测试复用一个临时库与独立连接；返回连接名，调用方在作用域结束时关闭并移除。
struct TestDatabase {
    QTemporaryDir dir;
    QString connection;
    QSqlDatabase database;

    TestDatabase()
    {
        connection = uniqueConnection(QStringLiteral("xq_storage_support"));
        database = QSqlDatabase::addDatabase(QStringLiteral("QSQLITE"), connection);
        database.setDatabaseName(dir.filePath(QStringLiteral("data.db")));
        REQUIRE(database.open());
    }

    ~TestDatabase()
    {
        database.close();
        database = QSqlDatabase();
        QSqlDatabase::removeDatabase(connection);
    }

    QVariant pragma(const QString &statement)
    {
        QSqlQuery query(database);
        if (!query.exec(statement) || !query.next()) {
            return {};
        }
        return query.value(0);
    }

    bool exec(const QString &statement)
    {
        QSqlQuery query(database);
        return query.exec(statement);
    }
};

}  // namespace

TEST_CASE("configureConnection applies WAL and performance pragmas", "[storage][support]")
{
    if (!sqlDriverReady()) {
        SKIP("QSQLITE driver is not available in this environment");
    }

    TestDatabase fixture;
    QString error;
    REQUIRE(xieqian::storage::configureConnection(fixture.database, &error));
    REQUIRE(error.isEmpty());

    REQUIRE(fixture.pragma(QStringLiteral("PRAGMA journal_mode")).toString().compare(
                QStringLiteral("wal"), Qt::CaseInsensitive)
            == 0);
    // 主动分级 checkpoint：关闭 SQLite 默认 1000 页自动 checkpoint（由 BackendBridge 治理）。
    REQUIRE(fixture.pragma(QStringLiteral("PRAGMA wal_autocheckpoint")).toInt() == 0);
    REQUIRE(fixture.pragma(QStringLiteral("PRAGMA synchronous")).toInt() == 1);
    REQUIRE(fixture.pragma(QStringLiteral("PRAGMA busy_timeout")).toInt() == 5000);
    REQUIRE(fixture.pragma(QStringLiteral("PRAGMA cache_size")).toInt() == -32000);
    REQUIRE(fixture.pragma(QStringLiteral("PRAGMA temp_store")).toInt() == 2);
}

TEST_CASE("runInTransaction commits a successful batch", "[storage][support]")
{
    if (!sqlDriverReady()) {
        SKIP("QSQLITE driver is not available in this environment");
    }

    TestDatabase fixture;
    REQUIRE(fixture.exec(QStringLiteral(
        "CREATE TABLE samples(id INTEGER PRIMARY KEY AUTOINCREMENT, label TEXT NOT NULL)")));

    QString error;
    const bool ok = xieqian::storage::runInTransaction(
        fixture.database,
        [&fixture, &error]() {
            QSqlQuery query(fixture.database);
            if (!query.prepare(QStringLiteral("INSERT INTO samples(label) VALUES(?)"))) {
                error = query.lastError().text();
                return false;
            }
            for (const QString &label : {QStringLiteral("a"), QStringLiteral("b")}) {
                query.bindValue(0, label);
                if (!query.exec()) {
                    error = query.lastError().text();
                    return false;
                }
            }
            return true;
        },
        &error);
    REQUIRE(ok);
    REQUIRE(error.isEmpty());

    QSqlQuery count(fixture.database);
    REQUIRE(count.exec(QStringLiteral("SELECT COUNT(*) FROM samples")));
    REQUIRE(count.next());
    REQUIRE(count.value(0).toInt() == 2);
}

TEST_CASE("runInTransaction rolls back all rows when work returns false", "[storage][support]")
{
    if (!sqlDriverReady()) {
        SKIP("QSQLITE driver is not available in this environment");
    }

    TestDatabase fixture;
    REQUIRE(fixture.exec(QStringLiteral(
        "CREATE TABLE samples(id INTEGER PRIMARY KEY AUTOINCREMENT, label TEXT NOT NULL)")));

    QString error;
    const bool ok = xieqian::storage::runInTransaction(
        fixture.database,
        [&fixture]() {
            QSqlQuery query(fixture.database);
            if (!query.exec(QStringLiteral("INSERT INTO samples(label) VALUES('first')"))) {
                return false;
            }
            if (!query.exec(QStringLiteral("INSERT INTO samples(label) VALUES('second')"))) {
                return false;
            }
            // 模拟“历史已写、状态更新失败”的中途失败：必须整批回滚。
            return false;
        },
        &error);
    REQUIRE_FALSE(ok);

    QSqlQuery count(fixture.database);
    REQUIRE(count.exec(QStringLiteral("SELECT COUNT(*) FROM samples")));
    REQUIRE(count.next());
    REQUIRE(count.value(0).toInt() == 0);

    // 回滚后连接仍可继续使用并写入新事务。
    REQUIRE(fixture.exec(QStringLiteral("INSERT INTO samples(label) VALUES('after')")));
    QSqlQuery after(fixture.database);
    REQUIRE(after.exec(QStringLiteral("SELECT label FROM samples")));
    REQUIRE(after.next());
    REQUIRE(after.value(0).toString() == QStringLiteral("after"));
}

TEST_CASE("runInTransaction rolls back and rethrows when work throws", "[storage][support]")
{
    if (!sqlDriverReady()) {
        SKIP("QSQLITE driver is not available in this environment");
    }

    TestDatabase fixture;
    REQUIRE(fixture.exec(QStringLiteral(
        "CREATE TABLE samples(id INTEGER PRIMARY KEY AUTOINCREMENT, label TEXT NOT NULL)")));

    QString error;
    REQUIRE_THROWS_AS(
        xieqian::storage::runInTransaction(
            fixture.database,
            [&fixture]() -> bool {
                QSqlQuery query(fixture.database);
                (void)query.exec(QStringLiteral("INSERT INTO samples(label) VALUES('boom')"));
                throw std::runtime_error("synthetic failure");
            },
            &error),
        std::runtime_error);

    QSqlQuery count(fixture.database);
    REQUIRE(count.exec(QStringLiteral("SELECT COUNT(*) FROM samples")));
    REQUIRE(count.next());
    REQUIRE(count.value(0).toInt() == 0);
}

TEST_CASE("beginImmediate holds the write lock and rollback releases it", "[storage][support]")
{
    if (!sqlDriverReady()) {
        SKIP("QSQLITE driver is not available in this environment");
    }

    TestDatabase fixture;
    REQUIRE(fixture.exec(QStringLiteral(
        "CREATE TABLE samples(id INTEGER PRIMARY KEY AUTOINCREMENT, label TEXT NOT NULL)")));

    QString error;
    REQUIRE(xieqian::storage::beginImmediate(fixture.database, &error));
    REQUIRE(fixture.exec(QStringLiteral("INSERT INTO samples(label) VALUES('locked')")));
    xieqian::storage::rollback(fixture.database);

    QSqlQuery count(fixture.database);
    REQUIRE(count.exec(QStringLiteral("SELECT COUNT(*) FROM samples")));
    REQUIRE(count.next());
    REQUIRE(count.value(0).toInt() == 0);

    // 释放后仍能开启新事务。
    REQUIRE(xieqian::storage::beginImmediate(fixture.database, &error));
    REQUIRE(fixture.exec(QStringLiteral("INSERT INTO samples(label) VALUES('next')")));
    REQUIRE(xieqian::storage::commit(fixture.database, &error));
    QSqlQuery after(fixture.database);
    REQUIRE(after.exec(QStringLiteral("SELECT label FROM samples")));
    REQUIRE(after.next());
    REQUIRE(after.value(0).toString() == QStringLiteral("next"));
}

TEST_CASE("walSizeBytes reports WAL growth and walCheckpoint reclaims it", "[storage][wal]")
{
    if (!sqlDriverReady()) {
        SKIP("QSQLITE driver is not available in this environment");
    }

    TestDatabase fixture;
    QString error;
    REQUIRE(xieqian::storage::configureConnection(fixture.database, &error));
    const QString dbPath = fixture.dir.filePath(QStringLiteral("data.db"));

    // 尚未写入：配置连接后还没有 -wal 文件；不存在的路径也返回 0。
    REQUIRE(xieqian::storage::walSizeBytes(dbPath) == 0);
    REQUIRE(xieqian::storage::walSizeBytes(fixture.dir.filePath(QStringLiteral("missing.db"))) == 0);

    REQUIRE(fixture.exec(QStringLiteral(
        "CREATE TABLE samples(id INTEGER PRIMARY KEY AUTOINCREMENT, label TEXT NOT NULL)")));
    // 建表本身是一次写事务：WAL 已产生并开始累积帧。
    REQUIRE(xieqian::storage::walSizeBytes(dbPath) > 0);

    const QString payload(600, QLatin1Char('a'));
    const auto writeRows = [&fixture, &payload](int first, int count) {
        REQUIRE(xieqian::storage::beginImmediate(fixture.database));
        QSqlQuery insert(fixture.database);
        REQUIRE(insert.prepare(QStringLiteral("INSERT INTO samples(label) VALUES(?)")));
        for (int i = first; i < first + count; ++i) {
            insert.bindValue(0, QString::number(i) + payload);
            REQUIRE(insert.exec());
        }
        QString commitError;
        REQUIRE(xieqian::storage::commit(fixture.database, &commitError));
    };

    writeRows(0, 200);
    const qint64 walAfterWrite = xieqian::storage::walSizeBytes(dbPath);
    REQUIRE(walAfterWrite > 0);
    // 传 -wal 后缀路径等价。
    REQUIRE(xieqian::storage::walSizeBytes(dbPath + QStringLiteral("-wal")) == walAfterWrite);

    // PASSIVE：完成 checkpoint 但不截断 WAL 文件。
    const xieqian::storage::CheckpointResult passive =
        xieqian::storage::walCheckpoint(fixture.database, QStringLiteral("PASSIVE"));
    REQUIRE(passive.ok);
    REQUIRE(passive.error.isEmpty());
    REQUIRE_FALSE(passive.busy);
    REQUIRE(passive.logFrames > 0);
    REQUIRE(passive.checkpointedFrames == passive.logFrames);
    REQUIRE(xieqian::storage::walSizeBytes(dbPath) > 0);

    // 模式大小写不敏感；再写一批后 FULL 仍不截断文件，但帧全部回写。
    writeRows(200, 100);
    REQUIRE(xieqian::storage::walSizeBytes(dbPath) > 0);
    const xieqian::storage::CheckpointResult full =
        xieqian::storage::walCheckpoint(fixture.database, QStringLiteral("full"));
    REQUIRE(full.ok);
    REQUIRE_FALSE(full.busy);
    REQUIRE(full.logFrames > 0);
    REQUIRE(full.checkpointedFrames == full.logFrames);
    REQUIRE(xieqian::storage::walSizeBytes(dbPath) > 0);

    // TRUNCATE：WAL 文件截断为 0，数据完整保留且仍可继续写入。
    const xieqian::storage::CheckpointResult truncate =
        xieqian::storage::walCheckpoint(fixture.database, QStringLiteral("TRUNCATE"));
    REQUIRE(truncate.ok);
    REQUIRE_FALSE(truncate.busy);
    REQUIRE(truncate.checkpointedFrames == truncate.logFrames);
    REQUIRE(xieqian::storage::walSizeBytes(dbPath) == 0);

    QSqlQuery count(fixture.database);
    REQUIRE(count.exec(QStringLiteral("SELECT COUNT(*) FROM samples")));
    REQUIRE(count.next());
    REQUIRE(count.value(0).toInt() == 300);

    writeRows(300, 1);
    REQUIRE(xieqian::storage::walSizeBytes(dbPath) > 0);
    QSqlQuery after(fixture.database);
    REQUIRE(after.exec(QStringLiteral("SELECT label FROM samples ORDER BY id DESC LIMIT 1")));
    REQUIRE(after.next());
    REQUIRE(after.value(0).toString() == QStringLiteral("300") + payload);
}

TEST_CASE("walCheckpoint rejects invalid modes and reports busy with an active reader", "[storage][wal]")
{
    if (!sqlDriverReady()) {
        SKIP("QSQLITE driver is not available in this environment");
    }

    TestDatabase fixture;
    QString error;
    REQUIRE(xieqian::storage::configureConnection(fixture.database, &error));
    REQUIRE(fixture.exec(QStringLiteral(
        "CREATE TABLE samples(id INTEGER PRIMARY KEY AUTOINCREMENT, label TEXT NOT NULL)")));
    const QString dbPath = fixture.dir.filePath(QStringLiteral("data.db"));

    // 非法模式（包括 SQLite 支持但本包装层不接受的 RESTART）直接拒绝。
    for (const QString &mode : {QStringLiteral("RESTART"), QStringLiteral("bogus"),
                                QStringLiteral("")}) {
        const xieqian::storage::CheckpointResult rejected =
            xieqian::storage::walCheckpoint(fixture.database, mode);
        REQUIRE_FALSE(rejected.ok);
        REQUIRE_FALSE(rejected.error.isEmpty());
    }

    QSqlQuery insert(fixture.database);
    REQUIRE(insert.exec(QStringLiteral("INSERT INTO samples(label) VALUES('first')")));
    REQUIRE(xieqian::storage::walSizeBytes(dbPath) > 0);

    // 第二个连接持有读事务（旧快照），使 TRUNCATE checkpoint 无法完成。
    const QString readerConnection =
        uniqueConnection(QStringLiteral("xq_storage_support_reader"));
    {
        QSqlDatabase reader = QSqlDatabase::addDatabase(QStringLiteral("QSQLITE"), readerConnection);
        reader.setDatabaseName(dbPath);
        reader.setConnectOptions(QStringLiteral("QSQLITE_BUSY_TIMEOUT=5000"));
        REQUIRE(reader.open());
        {
            QSqlQuery begin(reader);
            REQUIRE(begin.exec(QStringLiteral("BEGIN")));
            QSqlQuery read(reader);
            REQUIRE(read.exec(QStringLiteral("SELECT COUNT(*) FROM samples")));
            REQUIRE(read.next());
            REQUIRE(read.value(0).toInt() == 1);
        }
        // 读事务保持打开期间，主连接再写入一页，让 WAL 有读者尚需的帧。
        QSqlQuery write(fixture.database);
        REQUIRE(write.exec(QStringLiteral("INSERT INTO samples(label) VALUES('second')")));

        // 不让 checkpoint 等待 busy_timeout（否则测试会卡 5s），立即返回 busy=1。
        REQUIRE(fixture.exec(QStringLiteral("PRAGMA busy_timeout=0")));
        const xieqian::storage::CheckpointResult blocked =
            xieqian::storage::walCheckpoint(fixture.database, QStringLiteral("TRUNCATE"));
        REQUIRE(blocked.ok);
        REQUIRE(blocked.busy);
        REQUIRE(xieqian::storage::walSizeBytes(dbPath) > 0);

        // 读事务结束后同一连接可正常 TRUNCATE。
        {
            QSqlQuery commit(reader);
            REQUIRE(commit.exec(QStringLiteral("COMMIT")));
        }
        reader.close();
    }
    QSqlDatabase::removeDatabase(readerConnection);

    const xieqian::storage::CheckpointResult clean =
        xieqian::storage::walCheckpoint(fixture.database, QStringLiteral("TRUNCATE"));
    REQUIRE(clean.ok);
    REQUIRE_FALSE(clean.busy);
    REQUIRE(clean.checkpointedFrames == clean.logFrames);
    REQUIRE(xieqian::storage::walSizeBytes(dbPath) == 0);

    QSqlQuery count(fixture.database);
    REQUIRE(count.exec(QStringLiteral("SELECT COUNT(*) FROM samples")));
    REQUIRE(count.next());
    REQUIRE(count.value(0).toInt() == 2);
}

TEST_CASE("walCheckpoint fails cleanly on a closed connection", "[storage][wal]")
{
    if (!sqlDriverReady()) {
        SKIP("QSQLITE driver is not available in this environment");
    }

    TestDatabase fixture;
    fixture.database.close();
    const xieqian::storage::CheckpointResult result =
        xieqian::storage::walCheckpoint(fixture.database, QStringLiteral("PASSIVE"));
    REQUIRE_FALSE(result.ok);
    REQUIRE_FALSE(result.error.isEmpty());
}
