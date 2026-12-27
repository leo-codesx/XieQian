#include "storage_support.h"

#include <QSqlDatabase>
#include <QSqlError>
#include <QSqlQuery>

#include <exception>

namespace xieqian::storage {

namespace {

void assignError(QString *error, const QString &message)
{
    if (error != nullptr) {
        *error = message;
    }
}

bool execStatement(QSqlDatabase &database, const QString &sql, QString *error)
{
    QSqlQuery query(database);
    if (query.exec(sql)) {
        return true;
    }
    assignError(error, QStringLiteral("%1：%2").arg(sql, query.lastError().text()));
    return false;
}

}  // namespace

bool configureConnection(QSqlDatabase &database, QString *error)
{
    // 顺序有意义：先切 WAL，再设置同步级别与缓存参数；全部幂等。
    const QStringList pragmas{
        QStringLiteral("PRAGMA journal_mode=WAL"),
        QStringLiteral("PRAGMA synchronous=NORMAL"),
        QStringLiteral("PRAGMA busy_timeout=5000"),
        QStringLiteral("PRAGMA cache_size=-32000"),
        QStringLiteral("PRAGMA temp_store=MEMORY"),
        QStringLiteral("PRAGMA mmap_size=268435456"),
        QStringLiteral("PRAGMA foreign_keys=ON"),
    };
    for (const QString &pragma : pragmas) {
        if (!execStatement(database, pragma, error)) {
            return false;
        }
    }
    return true;
}

bool beginImmediate(QSqlDatabase &database, QString *error)
{
    return execStatement(database, QStringLiteral("BEGIN IMMEDIATE"), error);
}

bool commit(QSqlDatabase &database, QString *error)
{
    return execStatement(database, QStringLiteral("COMMIT"), error);
}

void rollback(QSqlDatabase &database)
{
    QSqlQuery query(database);
    (void)query.exec(QStringLiteral("ROLLBACK"));
}

bool runInTransaction(QSqlDatabase &database, const std::function<bool()> &work, QString *error)
{
    if (!beginImmediate(database, error)) {
        return false;
    }

    bool ok = false;
    try {
        ok = work();
    } catch (...) {
        rollback(database);
        throw;
    }

    if (!ok) {
        rollback(database);
        return false;
    }

    if (!commit(database, error)) {
        rollback(database);
        return false;
    }
    return true;
}

}  // namespace xieqian::storage
