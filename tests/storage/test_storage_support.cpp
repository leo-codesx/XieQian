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
