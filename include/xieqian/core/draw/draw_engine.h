#pragma once

#include <cstddef>
#include <cstdint>
#include <memory>
#include <optional>
#include <random>
#include <string>
#include <unordered_set>
#include <vector>

#include "xieqian/core/roster/roster.h"

namespace xieqian::core {

// 策略枚举值直接对应 QML / 持久化配置里的 0/1/2，顺序不可改动。
enum class DrawStrategyKind { Random = 0, NoRepeat = 1, Weighted = 2 };

// 随机源抽象：core 不依赖 Qt。默认实现 SystemRandomSource 用操作系统熵源；
// 生产层可注入 QRandomGenerator::system() 适配器，测试注入固定序列 / 确定性 PRNG。
// nextUInt64() 必须返回 64 位无符号随机值，且不抛异常。
class RandomSource
{
public:
    virtual ~RandomSource() = default;
    virtual std::uint64_t nextUInt64() = 0;
};

// 默认随机源：std::random_device（操作系统熵源）。不可拷贝、不可移动。
class SystemRandomSource final : public RandomSource
{
public:
    std::uint64_t nextUInt64() override;

private:
    std::random_device device_;
};

// 无模偏差均匀分布：返回 [0, bound)。
// bound <= 1 直接返回 0（不消耗随机数）；bound > 1 时用拒绝采样丢弃落在
// [0, threshold) 的随机值，threshold = (0 - bound) % bound = 2^64 mod bound，
// 使可接受区间长度恰为 bound 的整数倍，再取模即无偏。
[[nodiscard]] std::uint64_t uniformBelow(RandomSource &source, std::uint64_t bound);

// 一次抽取的审计快照。index 是传入 pool 中的原始下标。
struct DrawPick {
    std::size_t index = 0;
    // Weighted 非兜底：r ∈ [1, totalWeight]；Random / NoRepeat / Weighted 兜底：0-based 选中位置。
    std::int64_t randomValue = 0;
    // Weighted 非兜底：该轮候选总权重；Random / NoRepeat / Weighted 兜底：该轮候选人数。
    std::int64_t totalWeight = 0;
    // 被选中条目的有效权重：Weighted 非兜底为夹紧后的权重；Random / NoRepeat / 兜底为 1。
    std::int64_t pickedWeight = 0;
    // true 表示 Weighted 本轮剩余候选权重全为 0，退回等概率选择。
    bool fallback = false;
};

struct DrawOutcome {
    std::vector<Participant> winners;
    std::vector<std::size_t> indices;
    std::vector<DrawPick> picks;
    DrawStrategyKind strategy = DrawStrategyKind::Random;
    std::string strategyName;
};

struct DrawContext {
    std::vector<Participant> entries;
    std::vector<std::string> alreadyDrawn;
    int count = 0;
};

// 策略契约：select 必须是纯函数——不修改 context、不碰数据库 / 全局状态，
// 只通过传入的 RandomSource 取随机数；相同 context + 相同随机序列必得相同 outcome。
class DrawStrategy
{
public:
    virtual ~DrawStrategy() = default;
    [[nodiscard]] virtual DrawOutcome select(const DrawContext &context, RandomSource &random) const = 0;
    [[nodiscard]] virtual std::string name() const = 0;
    [[nodiscard]] virtual DrawStrategyKind kind() const = 0;
};

// 等概率、无放回；忽略 alreadyDrawn。每次从未选候选中用 uniformBelow 选择。
class RandomStrategy final : public DrawStrategy
{
public:
    [[nodiscard]] DrawOutcome select(const DrawContext &context, RandomSource &random) const override;
    [[nodiscard]] std::string name() const override;
    [[nodiscard]] DrawStrategyKind kind() const override;
};

// 防连抽、无放回：先从「未抽中」候选中抽，不足时再从「已抽中」候选补（保持旧契约）。
// alreadyDrawn 由调用方通过 context 传入；策略本身不写任何状态。
class NoRepeatStrategy final : public DrawStrategy
{
public:
    [[nodiscard]] DrawOutcome select(const DrawContext &context, RandomSource &random) const override;
    [[nodiscard]] std::string name() const override;
    [[nodiscard]] DrawStrategyKind kind() const override;
};

// 加权、无放回：每轮对剩余候选中 weight > 0 的条目重建整数前缀和，
// total = sum；r = uniformBelow(total) + 1；std::lower_bound(prefix, r) 定位。
// 单个权重先夹到 [0, kMaxWeightMilli]，总和做饱和加法防溢出；
// 剩余候选权重全 0 时该轮退回等概率（pick.fallback = true）。
class WeightedStrategy final : public DrawStrategy
{
public:
    [[nodiscard]] DrawOutcome select(const DrawContext &context, RandomSource &random) const override;
    [[nodiscard]] std::string name() const override;
    [[nodiscard]] DrawStrategyKind kind() const override;
};

// 工厂：未知枚举值按 Random 处理。
[[nodiscard]] std::unique_ptr<DrawStrategy> makeDrawStrategy(DrawStrategyKind kind);

class DrawEngine
{
public:
    // 默认使用 SystemRandomSource；生产层可注入 QRandomGenerator 适配器，测试注入确定性随机源。
    explicit DrawEngine(std::unique_ptr<RandomSource> random = std::make_unique<SystemRandomSource>());
    ~DrawEngine() = default;

    DrawEngine(const DrawEngine &) = delete;
    DrawEngine &operator=(const DrawEngine &) = delete;
    DrawEngine(DrawEngine &&) noexcept = default;
    DrawEngine &operator=(DrawEngine &&) noexcept = default;

    // 按策略从 pool 中无放回抽取至多 count 名，返回中签者、原始下标与逐轮审计快照。
    // count <= 0 或 pool 为空返回空 outcome；count > pool.size() 时截断为整个池；
    // 未知策略值按 Random 处理；不抛异常。
    // NoRepeat 会把本轮中签者写回引擎内存的已抽中集合（drawOne/drawMultiple 不会）。
    [[nodiscard]] DrawOutcome draw(const std::vector<Participant> &pool, int count, DrawStrategyKind strategy);

    [[nodiscard]] std::optional<std::string> drawOne(const Roster &roster);
    [[nodiscard]] std::vector<std::string> drawMultiple(const Roster &roster, std::size_t count);

    // 随机分组：Fisher-Yates 打乱后均匀分配，各组人数差不超过 1，余数优先补到靠前的组；
    // groupCount 超过池容量时按池容量分组，groupCount 非正或池为空时返回空列表。
    [[nodiscard]] std::vector<std::vector<Participant>> randomGroup(const std::vector<Participant> &pool,
                                                                     int groupCount);

    // 随机排座位：用 Fisher-Yates 返回打乱顺序后的名单副本，原池顺序不变。
    [[nodiscard]] std::vector<Participant> randomSeat(const std::vector<Participant> &pool);

    // NoRepeat 已抽中历史：清空 / 整体恢复（事务回滚用）/ 字典序返回全部已抽中标识。
    void clearDrawnHistory();
    void setDrawnHistory(const std::vector<std::string> &drawnIds);
    [[nodiscard]] std::vector<std::string> drawnHistory() const;
    [[nodiscard]] bool isDrawn(const Participant &participant) const;

private:
    std::unique_ptr<RandomSource> random_;
    // 已中签集合：千人名单下“每人查一次”不能是线性扫描；对外按字典序返回。
    std::unordered_set<std::string> drawnIds_;
};

}  // namespace xieqian::core
