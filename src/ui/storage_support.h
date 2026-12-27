#pragma once

#include <functional>

#include <QString>

class QSqlDatabase;

namespace xieqian::storage {

// 统一连接参数：WAL + synchronous=NORMAL + busy_timeout + 页缓存/内存临时表/内存映射。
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

}  // namespace xieqian::storage
