#include "storage_support.h"

#include <QFileInfo>
#include <QSqlDatabase>
#include <QSqlError>
#include <QSqlQuery>

#include <algorithm>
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
    // wal_autocheckpoint=0：停用 SQLite 默认的 1000 页自动 checkpoint，
    // 改由 BackendBridge 的主动分级策略（50 次写入 / 5s / 8MB 阈值）治理 WAL。
    const QStringList pragmas{
        QStringLiteral("PRAGMA journal_mode=WAL"),
        QStringLiteral("PRAGMA wal_autocheckpoint=0"),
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

qint64 walSizeBytes(const QString &databasePath)
{
    if (databasePath.isEmpty()) {
        return 0;
    }
    QString path = databasePath;
    if (!path.endsWith(QStringLiteral("-wal"))) {
        path += QStringLiteral("-wal");
    }
    const QFileInfo info(path);
    if (!info.exists() || !info.isFile()) {
        return 0;
    }
    return std::max<qint64>(0, info.size());
}

CheckpointResult walCheckpoint(QSqlDatabase &database, const QString &mode)
{
    CheckpointResult result;

    const QString normalized = mode.trimmed().toUpper();
    if (normalized != QStringLiteral("PASSIVE") && normalized != QStringLiteral("FULL")
        && normalized != QStringLiteral("TRUNCATE")) {
        result.error = QStringLiteral("不支持的 WAL checkpoint 模式：%1").arg(mode);
        return result;
    }
    if (!database.isValid() || !database.isOpen()) {
        result.error = QStringLiteral("数据库连接未打开，无法执行 WAL checkpoint");
        return result;
    }

    QSqlQuery query(database);
    if (!query.exec(QStringLiteral("PRAGMA wal_checkpoint(%1)").arg(normalized))) {
        result.error = query.lastError().text();
        return result;
    }
    // PRAGMA wal_checkpoint 返回一行三列：(busy, log, checkpointed)。
    if (!query.next()) {
        result.error = QStringLiteral("PRAGMA wal_checkpoint 未返回结果");
        return result;
    }
    result.busy = query.value(0).toInt() != 0;
    result.logFrames = query.value(1).toLongLong();
    result.checkpointedFrames = query.value(2).toLongLong();
    result.ok = true;
    return result;
}

}  // namespace xieqian::storage
