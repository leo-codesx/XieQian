#pragma once

#include <functional>

#include <QtGlobal>
#include <QString>

class QSqlDatabase;

namespace xieqian::storage {

// 统一连接参数：WAL + synchronous=NORMAL + busy_timeout + 页缓存/内存临时表/内存映射。
// 同时关闭 SQLite 默认的 1000 页自动 checkpoint（wal_autocheckpoint=0），由 BackendBridge
// 按写入节奏分级主动 checkpoint，避免默认自动 checkpoint 在高频写入时造成 IO 突刺。
// 只在 open() 成功后调用；返回 false 时 error 给出第一条失败原因。
bool configureConnection(QSqlDatabase &database, QString *error = nullptr);

// 写事务统一走 BEGIN IMMEDIATE：在“读-算-写”开始前就拿到写锁，
// 避免并发写入时从读锁升级失败（SQLITE_BUSY）。只支持单连接串行使用。
bool beginImmediate(QSqlDatabase &database, QString *error = nullptr);
bool commit(QSqlDatabase &database, QString *error = nullptr);
void rollback(QSqlDatabase &database);

// 在一个 BEGIN IMMEDIATE 事务中执行 work：work 返回 false 或抛异常时回滚。
// 不吞异常：异常会在回滚后继续抛给调用方。
bool runInTransaction(QSqlDatabase &database, const std::function<bool()> &work,
                      QString *error = nullptr);

// PRAGMA wal_checkpoint 的结果：对应 (busy, log, checkpointed) 三列。
// busy=true 表示存在读者/其它连接使 checkpoint 未完全完成（不是错误，可稍后重试）；
// logFrames / checkpointedFrames 为 WAL 日志帧数与已回写帧数（非 WAL 库可能为 -1）。
struct CheckpointResult {
    bool ok = false;
    bool busy = false;
    qint64 logFrames = 0;
    qint64 checkpointedFrames = 0;
    QString error;
};

// 读取 databasePath 对应 -wal 伴生文件的大小（字节）；文件不存在返回 0。
// databasePath 传 data.db 路径；若本身以 -wal 结尾也兼容。
[[nodiscard]] qint64 walSizeBytes(const QString &databasePath);

// 执行 PRAGMA wal_checkpoint(mode)。mode 只接受 PASSIVE / FULL / TRUNCATE（大小写不敏感）；
// 非法模式、连接未打开或 SQL 失败返回 ok=false 并在 error 给出原因。
// 调用方必须保证连接上没有未结束的显式事务；本函数只执行 checkpoint，不会提交/回滚事务。
[[nodiscard]] CheckpointResult walCheckpoint(QSqlDatabase &database, const QString &mode);

}  // namespace xieqian::storage
