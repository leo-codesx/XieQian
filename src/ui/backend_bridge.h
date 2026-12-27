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

#include "storage_recovery.h"
#include "xieqian/core/draw/draw_engine.h"
#include "xieqian/core/draw/genshin_gacha.h"
#include "xieqian/core/roster/roster.h"

class QJsonObject;
class QTimer;
template <typename T>
class QFutureWatcher;

/*!
    撷签后端桥：QML 的唯一数据入口。
    V1.2.8 起不再包含任何 AI / 网络能力；抽奖使用整数权重与系统熵源，
    历史与防连抽状态在同一个 SQLite 事务内落盘，配置独立保存在 config.json。
*/
class BackendBridge : public QObject
{
    Q_OBJECT
    Q_PROPERTY(int rosterCount READ rosterCount NOTIFY rosterUpdated)
    Q_PROPERTY(int drawCount READ drawCount NOTIFY drawSettingsChanged)
    Q_PROPERTY(int drawStrategy READ drawStrategy NOTIFY drawSettingsChanged)
    Q_PROPERTY(bool soundEnabled READ soundEnabled WRITE setSoundEnabled NOTIFY soundEnabledChanged)
    Q_PROPERTY(bool motionEnabled READ motionEnabled WRITE setMotionEnabled NOTIFY motionEnabledChanged)
    Q_PROPERTY(QVariantList customWheels READ customWheels NOTIFY customWheelsChanged)
    Q_PROPERTY(bool storageReady READ storageReady NOTIFY storageReadyChanged)
    Q_PROPERTY(QString storageError READ storageError NOTIFY storageReadyChanged)
    Q_PROPERTY(QString databasePath READ databasePath NOTIFY databasePathChanged)
    // ── 祈愿设置（config.json）──
    Q_PROPERTY(bool genshinModeEnabled READ genshinModeEnabled WRITE setGenshinModeEnabled NOTIFY genshinSettingsChanged)
    Q_PROPERTY(bool capturingRadianceEnabled READ capturingRadianceEnabled WRITE setCapturingRadianceEnabled NOTIFY genshinSettingsChanged)
    Q_PROPERTY(bool genshinDemoRadiance READ genshinDemoRadiance WRITE setGenshinDemoRadiance NOTIFY genshinSettingsChanged)
    Q_PROPERTY(int genshinQuality READ genshinQuality WRITE setGenshinQuality NOTIFY genshinSettingsChanged)
    Q_PROPERTY(bool genshinFullTenPull READ genshinFullTenPull WRITE setGenshinFullTenPull NOTIFY genshinSettingsChanged)
    // ── 祈愿保底状态（SQLite genshin_pity）──
    Q_PROPERTY(int pity5 READ pity5 NOTIFY genshinStateChanged)
    Q_PROPERTY(int pity4 READ pity4 NOTIFY genshinStateChanged)
    Q_PROPERTY(bool guaranteedUP READ guaranteedUP NOTIFY genshinStateChanged)
    Q_PROPERTY(int radianceCounter READ radianceCounter NOTIFY genshinStateChanged)
    Q_PROPERTY(int genshinPulls READ genshinPulls NOTIFY genshinStateChanged)
    // ── 流畅性：轻量 RSS 监控（15s 轮询，>300MB 发 memoryPressure）──
    Q_PROPERTY(int processMemoryMb READ processMemoryMb NOTIFY memoryUpdated)
    Q_PROPERTY(bool storageMaintenanceBusy READ storageMaintenanceBusy NOTIFY storageMaintenanceChanged)

public:
    explicit BackendBridge(QObject *parent = nullptr);
    ~BackendBridge() override;

    // ── 抽签 ──
    Q_INVOKABLE QString drawWinner();
    Q_INVOKABLE QVariantList drawMultipleWinners();
    // 自定义转盘：选项均分概率，由后端系统随机源抽出一个值并写入历史/审计。
    Q_INVOKABLE QString drawCustomOption(const QStringList &options);
    Q_INVOKABLE void updateDrawSettings(int count, int strategy);
    Q_INVOKABLE void resetDrawStats();

    // ── 名单 ──
    Q_INVOKABLE QString chooseRosterFilePath();
    // 在后台线程解析名单文件（编码识别 + 分列），完成后通过 rosterImportFinished 回主线程；
    // requestId 用于区分同时发起的多个导入请求。
    Q_INVOKABLE void requestRosterImport(const QString &filePath, const QString &requestId);
    Q_INVOKABLE int appendEntriesToRoster(const QVariantList &entries);
    Q_INVOKABLE QVariantList getParticipantsWithStatus();
    // 转盘扇区宽度与真实中奖概率共用同一份有效权重。
    Q_INVOKABLE double getEffectiveWeight(const QString &id) const;
    Q_INVOKABLE void toggleParticipantStatus(int index);
    Q_INVOKABLE void updateParticipantWeight(const QString &id, double weight);
    Q_INVOKABLE bool removeParticipant(const QString &id);

    // ── 自定义转盘 ──
    Q_INVOKABLE bool saveCustomWheel(const QString &name, const QVariantList &options);
    Q_INVOKABLE bool removeCustomWheel(const QString &name);
    Q_INVOKABLE QString lastSelectedWheel() const;
    Q_INVOKABLE void setLastSelectedWheel(const QString &name);
    Q_INVOKABLE QVariantList customWheels() const;

    // ── 历史 ──
    Q_INVOKABLE QVariantList getHistory();
    Q_INVOKABLE void clearHistory();
    // 只清除名单、历史与本轮防连抽状态；自定义转盘与偏好设置保留。
    Q_INVOKABLE void clearAllData();

    // ── 祈愿（原神式，独立于转盘 / 名单 / 历史）──
    // 每次祈愿在同一事务内写 genshin_pity + genshin_history；失败回滚内存状态并返回空列表，
    // 存储不可用时保留内存状态并返回结果（只保留在内存中）。
    Q_INVOKABLE QVariantList pullGenshinSingle();
    Q_INVOKABLE QVariantList pullGenshinTen();
    // 只清 pity5 / pity4 / guaranteedUP / radianceCounter；保留 totalPulls 与祈愿记录。
    Q_INVOKABLE void resetGenshinPity();
    Q_INVOKABLE QVariantList genshinHistory();  // 最近 100 条，倒序
    Q_INVOKABLE void clearGenshinHistory();

    // ── 流畅性：写冻结 / WAL 维护 / 异步历史 ──
    // 转盘或祈愿动画期间冻结 saveState() 的 debounce 落盘与 WAL checkpoint，false 后立即补做。
    Q_INVOKABLE void setWheelSpinning(bool spinning);
    // 主动执行一次分级 checkpoint（8MB 阈值）；动画期间/事务中调用会被推迟并返回 false。
    Q_INVOKABLE bool runStorageMaintenance();
    Q_INVOKABLE qint64 walSizeBytes() const;
    // 在工作线程把历史转成 QVariantList 后通过 historyReady 回主线程；getHistory() 保留兼容。
    Q_INVOKABLE void requestHistory(const QString &requestId);

    // ── 首次启动 ──
    Q_INVOKABLE bool isFirstRun() const;
    Q_INVOKABLE void markFirstRunSeen();

    // ── 备份与恢复 ──
    Q_INVOKABLE QString chooseBackupPath();
    Q_INVOKABLE QString chooseRestorePath();
    // 返回是否真正写盘成功；UI 必须据此提示，不能无条件报“成功”。
    Q_INVOKABLE bool exportData(const QString &filePath);
    Q_INVOKABLE bool importData(const QString &filePath);
    Q_INVOKABLE QString lastError() const;

    // ── 运行时信息 ──
    Q_INVOKABLE qint64 monotonicMilliseconds() const;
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
    bool storageReady() const;
    QString storageError() const;
    QString databasePath() const;
    bool genshinModeEnabled() const;
    void setGenshinModeEnabled(bool enabled);
    bool capturingRadianceEnabled() const;
    void setCapturingRadianceEnabled(bool enabled);
    bool genshinDemoRadiance() const;
    void setGenshinDemoRadiance(bool enabled);
    int genshinQuality() const;
    void setGenshinQuality(int quality);
    bool genshinFullTenPull() const;
    void setGenshinFullTenPull(bool enabled);
    int pity5() const;
    int pity4() const;
    bool guaranteedUP() const;
    int radianceCounter() const;
    int genshinPulls() const;
    int processMemoryMb() const;
    bool storageMaintenanceBusy() const;
    // 启动自检发现数据库损坏并被隔离时返回旧库路径，供 main.cpp 弹窗告知用户。
    QString recoveredDatabasePath() const;

signals:
    void rosterUpdated();
    void rosterImportFinished(const QString &requestId, const QVariantList &entries,
                              const QString &error);
    void historyUpdated();
    void drawSettingsChanged();
    void winnerDrawn(const QString &name);
    void winnersDrawn(const QStringList &names);
    void soundEnabledChanged();
    void motionEnabledChanged();
    void customWheelsChanged();
    void storageReadyChanged();
    void storageWriteFailed(const QString &reason);
    void storageRecovered(const QString &oldFile);
    void databasePathChanged();
    void genshinResultReady(const QVariantList &items);
    void genshinStateChanged();
    void genshinSettingsChanged();
    void genshinHistoryChanged();
    void historyReady(const QString &requestId, const QVariantList &history);
    void memoryUpdated();
    void memoryPressure(int rssMb);
    void storageMaintenanceChanged();

private:
    // 单条历史即一次中奖记录；审计快照字段写在首条记录上（同批共享）。
    struct HistoryEntry {
        QString name;
        QString time;
        QString drawBatch;
        int pickIndex = 0;
        int strategy = 0;
        qint64 randomValue = 0;
        qint64 totalWeight = 0;
        qint64 pickedWeight = 0;
        QString weightSnapshot;
        int poolSize = 0;
        QString poolDigest;
        bool fallback = false;
    };

    struct CustomWheel {
        QString name;
        QStringList options;
    };

    // 一条祈愿记录；pity5 / pity4 记录该抽发生时的累计垫抽数（含本次，1..90 / 1..10）。
    struct GenshinHistoryEntry {
        QString time;
        QString name;
        int rarity = 3;
        bool isFeatured = false;
        bool isCapturingRadiance = false;
        int pity5 = 0;
        int pity4 = 0;
    };

    // 抽签结果与审计
    QVariantList performRosterDraw(int requestedCount, bool single);
    QString performCustomWheelDraw(const QStringList &options);
    // 在已开启的写事务内插入历史；失败返回 false 并给出原因。
    bool insertHistoryRows(const QVector<HistoryEntry> &entries, QString &error);
    bool insertRoundStateRows(const QStringList &ids, QString &error);
    // 把同一批抽签的审计信息写入一组历史记录；快照只挂在首条。
    QVector<HistoryEntry> buildHistoryEntries(const std::vector<xieqian::core::Participant> &pool,
                                              const xieqian::core::DrawOutcome &outcome,
                                              bool includeSnapshot);
    [[nodiscard]] QString makeWeightSnapshot(const std::vector<xieqian::core::Participant> &pool) const;
    [[nodiscard]] QString makePoolDigest(const std::vector<xieqian::core::Participant> &pool) const;
    [[nodiscard]] QString makeBatchId() const;
    bool pruneHistoryRows(QString &error);
    void trimHistoryMemory();
    void trimHistoryToRetention();
    [[nodiscard]] static QVariantMap historyToVariant(const HistoryEntry &entry);

    // 祈愿：结果/记录转换与落库
    QVariantList performGenshinPull(int requestedCount);
    [[nodiscard]] QVector<GenshinHistoryEntry> buildGenshinHistoryEntries(
        const xieqian::core::GenshinPityState &before,
        const xieqian::core::GenshinPullOutcome &outcome) const;
    [[nodiscard]] static QVariantMap genshinItemToVariant(const xieqian::core::GenshinItem &item);
    [[nodiscard]] static QVariantMap genshinHistoryToVariant(const GenshinHistoryEntry &entry);
    [[nodiscard]] QVariantList buildGenshinHistoryList(int limit) const;
    bool upsertGenshinPityRow(const xieqian::core::GenshinPityState &state, QString &error);
    bool insertGenshinHistoryRows(const QVector<GenshinHistoryEntry> &entries, QString &error);
    bool pruneGenshinHistoryRows(QString &error);
    void trimGenshinHistoryMemory();

    // 流畅性：分级 WAL checkpoint / 内存监控
    void noteWriteCommitted();
    void scheduleStorageMaintenance();
    void refreshMemoryUsage();

    // 权重
    [[nodiscard]] double effectiveWeight(const xieqian::core::Participant &participant) const;
    // id → 下标索引：转盘刷新时 QML 会按人查询权重，线性扫描在千人名单上会退化成 O(n²)。
    void rebuildRosterIndex() const;
    void invalidateRosterIndex() const;

    // 配置（config.json）与状态（SQLite）分离
    [[nodiscard]] QString configFilePath() const;
    [[nodiscard]] bool loadConfig();
    [[nodiscard]] bool saveConfig();
    [[nodiscard]] bool readLegacyConfig(QHash<QString, QString> &config) const;
    [[nodiscard]] bool applyConfigObject(const QJsonObject &root, bool allowLegacyKeys);
    [[nodiscard]] QJsonObject configToJson() const;
    void applyConfigDefaults();

    // 导入导出
    void applyData(const QJsonObject &root);
    [[nodiscard]] QJsonObject stateToJson() const;
    // 合并短时间内的多次改动后落盘；退出与导入时走同步 flush。
    void saveState();
    void flushState();

    // SQLite 生命周期
    [[nodiscard]] bool openDatabase();
    void closeDatabase();
    [[nodiscard]] bool ensureSchema();
    void beginHealthCheck();
    void finishHealthCheck(const xieqian::storage::Health &health);
    [[nodiscard]] bool recoverFromCorruption(const QString &reason);
    [[nodiscard]] bool ensureWritableDataDirectory();
    // reloadConfig=false 用于启动健康检查：配置已在构造时预读，避免覆盖加载前用户改动。
    [[nodiscard]] bool readState(bool reloadConfig = true);
    [[nodiscard]] bool writeState();
    // 把 JSON 状态写成一份独立的 SQLite 数据库，供恢复时覆盖 data.db。
    [[nodiscard]] bool buildDatabaseFromState(const QString &dbPath, const QJsonObject &root,
                                              QString &error);
    // 关闭数据库后覆盖 data.db，再重新打开并加载；失败时尽力回滚到原库。
    [[nodiscard]] bool replaceDatabaseFromFile(const QString &sourcePath, QString &error);
    // 返回 false 表示发现了旧 JSON 但迁移写盘失败（此时内存中已载入旧数据，不再被空库覆盖）。
    [[nodiscard]] bool migrateLegacyJson();
    [[nodiscard]] QString dataFilePath();
    [[nodiscard]] QString legacyJsonPath();
    void raiseStorageError(const QString &message);

    std::shared_ptr<xieqian::core::Roster> roster_;
    std::unique_ptr<xieqian::core::DrawEngine> drawEngine_;
    mutable QHash<QString, std::size_t> rosterIndexById_;
    mutable bool rosterIndexDirty_ = true;
    QSqlDatabase database_;
    QTimer *saveTimer_ = nullptr;
    QTimer *maintenanceTimer_ = nullptr;
    QTimer *memoryTimer_ = nullptr;
    QFutureWatcher<xieqian::storage::Health> *healthWatcher_ = nullptr;

    QString dataDirectory_;
    std::vector<HistoryEntry> history_;
    std::vector<CustomWheel> customWheels_;
    std::unique_ptr<xieqian::core::GenshinGachaStrategy> genshinGacha_;
    std::unique_ptr<xieqian::core::RandomSource> genshinRandom_;
    xieqian::core::GenshinPityState genshinPity_;
    std::vector<GenshinHistoryEntry> genshinHistory_;
    QString activeWheelName_;
    QString lastSelectedWheel_;
    QString storageError_;
    QString lastError_;
    QString recoveredDatabasePath_;

    xieqian::core::DrawStrategyKind drawStrategy_ = xieqian::core::DrawStrategyKind::Random;
    int drawCount_ = 1;
    bool soundEnabled_ = true;
    bool motionEnabled_ = true;
    bool firstRunSeen_ = false;
    bool storageReady_ = false;
    // 磁盘名单/历史/祈愿/配置完成首次加载前，禁止以空内存回写数据库，也禁止抽奖/祈愿等写操作。
    bool stateLoaded_ = false;
    // 加载完成前收到 markFirstRunSeen()（欢迎弹窗），加载后补写，避免被 readState 覆盖。
    bool pendingFirstRunSeen_ = false;
    // 构造时已从 config.json 预读配置；损坏恢复时不再重读，保留加载窗口内的偏好改动。
    bool configPreloaded_ = false;
    bool healthHandled_ = false;
    bool dirty_ = false;
    bool historyRewritePending_ = false;
    bool roundStateRewritePending_ = false;
    bool genshinHistoryRewritePending_ = false;

    // 祈愿设置（config.json 持久化）
    bool genshinModeEnabled_ = true;
    bool capturingRadianceEnabled_ = true;
    bool genshinDemoRadiance_ = false;
    int genshinQuality_ = 0;
    bool genshinFullTenPull_ = false;

    // 流畅性运行时状态
    int processMemoryMb_ = 0;
    bool memoryPressureActive_ = false;
    bool wheelSpinning_ = false;
    bool deferredSave_ = false;
    bool storageMaintenanceBusy_ = false;
    bool maintenancePending_ = false;
    bool maintenanceScheduled_ = false;
    bool transactionActive_ = false;
    int writeTransactionCount_ = 0;
    qint64 lastObservedWalBytes_ = 0;
};
