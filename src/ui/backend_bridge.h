#pragma once

#include <cstddef>
#include <memory>
#include <vector>

#include <QHash>
#include <QObject>
#include <QSqlDatabase>
#include <QString>
#include <QStringList>
#include <QVariantList>
#include <QVariantMap>
#include <QVector>

#include "ai_manager.h"
#include "storage_recovery.h"
#include "xieqian/core/draw/draw_engine.h"
#include "xieqian/core/roster/roster.h"

class QJsonObject;
class QTimer;
template <typename T>
class QFutureWatcher;

class BackendBridge : public QObject
{
    Q_OBJECT
    Q_PROPERTY(int rosterCount READ rosterCount NOTIFY rosterUpdated)
    Q_PROPERTY(int drawCount READ drawCount NOTIFY drawSettingsChanged)
    Q_PROPERTY(int drawStrategy READ drawStrategy NOTIFY drawSettingsChanged)
    Q_PROPERTY(bool soundEnabled READ soundEnabled WRITE setSoundEnabled NOTIFY soundEnabledChanged)
    Q_PROPERTY(bool motionEnabled READ motionEnabled WRITE setMotionEnabled NOTIFY motionEnabledChanged)
    Q_PROPERTY(AiManager *aiManager READ aiManager CONSTANT)
    Q_PROPERTY(QVariantList customWheels READ customWheels NOTIFY customWheelsChanged)
    Q_PROPERTY(bool dynamicWeights READ dynamicWeights WRITE setDynamicWeights NOTIFY dynamicWeightsChanged)
    Q_PROPERTY(bool storageReady READ storageReady NOTIFY storageReadyChanged)
    Q_PROPERTY(QString storageError READ storageError NOTIFY storageReadyChanged)
    Q_PROPERTY(QString databasePath READ databasePath NOTIFY databasePathChanged)
    // 数据目录落在系统盘（或注册表 DataPath 缺失走了回退链）时为 true，
    // 界面据此显示“还原卡可能清空数据”的警示横幅
    Q_PROPERTY(bool dataPathWarning READ dataPathWarning NOTIFY databasePathChanged)

public:
    explicit BackendBridge(QObject *parent = nullptr);
    ~BackendBridge() override;

    Q_INVOKABLE QString drawWinner();
    Q_INVOKABLE QVariantList drawMultipleWinners();
    Q_INVOKABLE void updateDrawSettings(int count, int strategy);
    Q_INVOKABLE QString chooseRosterFilePath();
    // 在后台线程解析名单文件（编码识别 + 分列），完成后通过 rosterImportFinished 回主线程；
    // requestId 用于区分同时发起的多个导入请求
    Q_INVOKABLE void requestRosterImport(const QString &filePath, const QString &requestId);
    Q_INVOKABLE int appendEntriesToRoster(const QVariantList &entries);
    Q_INVOKABLE int applyScoreWeights(const QVariantList &entries);
    Q_INVOKABLE void resetDrawStats();
    Q_INVOKABLE void appendHistory(const QString &name);
    Q_INVOKABLE QVariantList getParticipantsWithStatus();
    // 转盘扇区宽度与真实中奖概率共用同一份有效权重
    Q_INVOKABLE double getEffectiveWeight(const QString &id) const;
    Q_INVOKABLE void toggleParticipantStatus(int index);
    Q_INVOKABLE void updateParticipantWeight(const QString &id, double weight);
    Q_INVOKABLE bool removeParticipant(const QString &id);
    Q_INVOKABLE bool saveCustomWheel(const QString &name, const QVariantList &options);
    Q_INVOKABLE bool removeCustomWheel(const QString &name);
    Q_INVOKABLE QString lastSelectedWheel() const;
    Q_INVOKABLE void setLastSelectedWheel(const QString &name);
    Q_INVOKABLE QVariantList getHistory();
    Q_INVOKABLE void clearHistory();
    // 只清除名单与历史；AI 配置、自定义转盘与偏好设置一律保留
    Q_INVOKABLE void clearAllData();
    Q_INVOKABLE void saveAIConfig(const QString &apiKey, const QString &baseUrl, const QString &model);
    Q_INVOKABLE QVariantMap getAIConfig();
    Q_INVOKABLE bool hasAIConfig() const;
    Q_INVOKABLE bool isFirstRun() const;
    Q_INVOKABLE void markFirstRunSeen();
    Q_INVOKABLE QString chooseRosterImagePath();
    Q_INVOKABLE QString chooseBackupPath();
    Q_INVOKABLE QString chooseRestorePath();
    // 返回是否真正写盘成功；UI 必须据此提示，不能无条件报“成功”
    Q_INVOKABLE bool exportData(const QString &filePath);
    Q_INVOKABLE bool importData(const QString &filePath);
    Q_INVOKABLE QString lastError() const;
    // 进程内单调毫秒，用于倒计时等不受系统时间修改影响的计算
    Q_INVOKABLE qint64 monotonicMilliseconds() const;
    // 运行时信息：供关于页展示，避免版本号/环境信息硬编码在 QML
    Q_INVOKABLE QString qtVersion() const;
    Q_INVOKABLE QString buildTimestamp() const;
    Q_INVOKABLE int schemaVersion() const;

    int rosterCount() const;

    int drawCount() const;
    int drawStrategy() const;

    bool soundEnabled() const;
    void setSoundEnabled(bool enabled);

    bool motionEnabled() const;
    void setMotionEnabled(bool enabled);

    AiManager *aiManager() const;

    QVariantList customWheels() const;

    bool dynamicWeights() const;
    void setDynamicWeights(bool enabled);

    bool storageReady() const;
    QString storageError() const;
    // 实际生效的数据目录（回退链逐级下探后的结果），供开发者页只读展示
    QString databasePath() const;
    bool dataPathWarning() const;
    // 启动自检发现数据库损坏并被隔离时返回旧库路径，供 main.cpp 弹窗告知用户
    QString recoveredDatabasePath() const;

signals:
    void rosterUpdated();
    void rosterImportFinished(const QString &requestId, const QVariantList &entries, const QString &error);
    void historyUpdated();
    void drawSettingsChanged();
    void winnerDrawn(const QString &name);
    void winnersDrawn(const QStringList &names);
    void soundEnabledChanged();
    void motionEnabledChanged();
    void customWheelsChanged();
    void dynamicWeightsChanged();
    void aiConfigChanged();
    void storageReadyChanged();
    void storageWriteFailed(const QString &reason);
    void storageRecovered(const QString &oldFile);
    void databasePathChanged();

private:
    struct HistoryEntry {
        QString name;
        QString time;
    };

    struct CustomWheel {
        QString name;
        QStringList options;
    };

    void recordDraw(const std::vector<xieqian::core::Participant> &winners);
    // 冻结抽奖快照：复制一份当前参与者；动态权重开启时把 effectiveWeight 写进副本，
    // 并通过 weights 输出与快照一一对应的权重数组，交给 DrawEngine 做纯加权采样。
    [[nodiscard]] std::vector<xieqian::core::Participant> buildDrawSnapshot(
        std::vector<double> &weights) const;
    [[nodiscard]] double calculateEffectiveWeight(const xieqian::core::Participant &participant) const;
    [[nodiscard]] double effectiveWeight(const xieqian::core::Participant &participant) const;
    // id → 下标索引：转盘刷新时 QML 会按人查询权重，线性扫描在千人名单上会退化成 O(n²)
    void rebuildRosterIndex() const;
    void invalidateRosterIndex() const;
    // 抽奖快照的权重取证日志：证明动态权重真的参与了本次抽样
    void logWeightSnapshot(const std::vector<xieqian::core::Participant> &snapshot,
                           const std::vector<double> &baseWeights) const;
    void logWinnerWeights(const std::vector<std::string> &winnerIds) const;
    void applyData(const QJsonObject &root);
    [[nodiscard]] QJsonObject stateToJson() const;
    // 合并短时间内的多次改动后落盘；退出与导入时走同步 flush
    void saveState();
    void flushState();
    [[nodiscard]] bool openDatabase();
    void closeDatabase();
    [[nodiscard]] bool ensureSchema();
    [[nodiscard]] bool migrateSchema();
    void beginHealthCheck();
    void finishHealthCheck(const xieqian::storage::Health &health);
    [[nodiscard]] bool recoverFromCorruption(const QString &reason);
    [[nodiscard]] bool ensureWritableDataDirectory();
    [[nodiscard]] bool readState();
    [[nodiscard]] bool writeState();
    // 把 JSON 状态写成一份独立的 SQLite 数据库，供恢复时覆盖 data.db
    [[nodiscard]] bool buildDatabaseFromState(const QString &dbPath, const QJsonObject &root,
                                              QString &error);
    // 关闭数据库后覆盖 data.db，再重新打开并加载；失败时尽力回滚到原库
    [[nodiscard]] bool replaceDatabaseFromFile(const QString &sourcePath, QString &error);
    // 返回 false 表示发现了旧 JSON 但迁移写盘失败（此时内存中已载入旧数据，不再被空库覆盖）
    [[nodiscard]] bool migrateLegacyJson();
    [[nodiscard]] QString dataFilePath();
    [[nodiscard]] QString legacyJsonPath();
    void raiseStorageError(const QString &message);

    std::shared_ptr<xieqian::core::Roster> roster_;
    std::unique_ptr<xieqian::core::DrawEngine> drawEngine_;
    // 用 mutable 缓存，让 const 查询接口也能命中索引
    mutable QHash<QString, std::size_t> rosterIndexById_;
    mutable bool rosterIndexDirty_ = true;
    std::unique_ptr<AiManager> aiManager_;
    QSqlDatabase database_;
    QTimer *saveTimer_ = nullptr;
    QFutureWatcher<xieqian::storage::Health> *healthWatcher_ = nullptr;
    QString dataDirectory_;
    std::vector<HistoryEntry> history_;
    std::vector<CustomWheel> customWheels_;
    QVector<HistoryEntry> pendingHistory_;
    QString activeWheelName_;
    QString lastSelectedWheel_;
    QString aiApiKey_;
    QString aiBaseUrl_;
    QString aiModel_;
    QString storageError_;
    QString lastError_;
    QString recoveredDatabasePath_;
    xieqian::core::DrawStrategy drawStrategy_ = xieqian::core::DrawStrategy::Random;
    int drawCount_ = 1;
    bool soundEnabled_ = true;
    bool motionEnabled_ = true;
    bool dynamicWeights_ = false;
    bool firstRunSeen_ = false;
    bool storageReady_ = false;
    bool dataPathWarning_ = false;
    bool healthHandled_ = false;
    bool dirty_ = false;
    bool historyRewritePending_ = false;
};
