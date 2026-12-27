#include "xieqian/core/draw/draw_engine.h"

#include <algorithm>
#include <cstddef>
#include <cstdint>
#include <iterator>
#include <limits>
#include <memory>
#include <numeric>
#include <string>
#include <unordered_set>
#include <utility>
#include <vector>

namespace xieqian::core {
namespace {

constexpr const char *kRandomName = "random";
constexpr const char *kNoRepeatName = "no_repeat";
constexpr const char *kWeightedName = "weighted";

// count <= 0 或池为空 → 0；count > 池容量 → 池容量。策略层据此截断，不抛异常。
std::size_t wantedCount(const DrawContext &context)
{
    if (context.count <= 0 || context.entries.empty()) {
        return 0;
    }
    return std::min(static_cast<std::size_t>(context.count), context.entries.size());
}

DrawOutcome emptyOutcome(DrawStrategyKind kind, const char *name)
{
    DrawOutcome outcome;
    outcome.strategy = kind;
    outcome.strategyName = name;
    return outcome;
}

void appendPick(DrawOutcome &outcome, const DrawContext &context, std::size_t index, std::int64_t randomValue,
                std::int64_t totalWeight, std::int64_t pickedWeight, bool fallback)
{
    DrawPick pick;
    pick.index = index;
    pick.randomValue = randomValue;
    pick.totalWeight = totalWeight;
    pick.pickedWeight = pickedWeight;
    pick.fallback = fallback;
    outcome.winners.push_back(context.entries[index]);
    outcome.indices.push_back(index);
    outcome.picks.push_back(pick);
}

// Fisher-Yates：从末尾向前，每轮在 [0, remaining) 中取均匀下标与当前位置交换。
void shuffleWith(RandomSource &random, std::vector<Participant> &items)
{
    for (std::size_t remaining = items.size(); remaining > 1; --remaining) {
        const auto slot = static_cast<std::size_t>(uniformBelow(random, remaining));
        std::swap(items[remaining - 1], items[slot]);
    }
}

// 加权总和的饱和加法：正常名单（≤ 100000 人 × 1e6 = 1e11）远不会触顶；
// 触顶时保持 int64 上限而不是溢出成负数（有符号溢出是 UB）。
Weight saturatedAdd(Weight total, Weight weight)
{
    constexpr Weight kMax = std::numeric_limits<Weight>::max();
    if (total > kMax - weight) {
        return kMax;
    }
    return total + weight;
}

}  // namespace

std::uint64_t SystemRandomSource::nextUInt64()
{
    using Result = std::random_device::result_type;
    if constexpr (sizeof(Result) >= sizeof(std::uint64_t)) {
        return static_cast<std::uint64_t>(device_());
    } else {
        // 多数平台 random_device::result_type 是 32 位：两次取熵拼成 64 位。
        const auto high = static_cast<std::uint64_t>(device_());
        const auto low = static_cast<std::uint64_t>(device_());
        return (high << 32) | (low & 0xFFFFFFFFu);
    }
}

std::uint64_t uniformBelow(RandomSource &source, std::uint64_t bound)
{
    if (bound <= 1) {
        return 0;
    }
    // threshold = (0 - bound) % bound = 2^64 mod bound（无符号回绕是良定义的）。
    // 丢弃 r < threshold：可接受区间 [threshold, 2^64) 的长度是 bound 的整数倍，
    // 此时 r % bound 严格均匀，不存在取模偏差。
    const std::uint64_t threshold = (std::uint64_t{0} - bound) % bound;
    for (;;) {
        const std::uint64_t value = source.nextUInt64();
        if (value >= threshold) {
            return value % bound;
        }
    }
}

DrawOutcome RandomStrategy::select(const DrawContext &context, RandomSource &random) const
{
    DrawOutcome outcome = emptyOutcome(kind(), kRandomName);
    const std::size_t wanted = wantedCount(context);
    if (wanted == 0) {
        return outcome;
    }

    std::vector<std::size_t> remaining(context.entries.size());
    std::iota(remaining.begin(), remaining.end(), std::size_t{0});
    outcome.winners.reserve(wanted);
    outcome.indices.reserve(wanted);
    outcome.picks.reserve(wanted);

    for (std::size_t round = 0; round < wanted; ++round) {
        // 每次从未选候选（remaining）中取一个位置，再按位置取出原始下标。
        const auto slot = static_cast<std::size_t>(uniformBelow(random, remaining.size()));
        const std::size_t index = remaining[slot];
        appendPick(outcome, context, index, static_cast<std::int64_t>(slot),
                   static_cast<std::int64_t>(remaining.size()), 1, false);
        remaining.erase(remaining.begin() + static_cast<std::ptrdiff_t>(slot));
    }
    return outcome;
}

std::string RandomStrategy::name() const
{
    return kRandomName;
}

DrawStrategyKind RandomStrategy::kind() const
{
    return DrawStrategyKind::Random;
}

DrawOutcome NoRepeatStrategy::select(const DrawContext &context, RandomSource &random) const
{
    DrawOutcome outcome = emptyOutcome(kind(), kNoRepeatName);
    const std::size_t wanted = wantedCount(context);
    if (wanted == 0) {
        return outcome;
    }

    // 在策略内部就地建立已抽中集合（局部变量，不写任何外部状态），
    // 保证千人名单下判定是 O(1) 而不是对 alreadyDrawn 线性扫描。
    const std::unordered_set<std::string> drawn(context.alreadyDrawn.begin(), context.alreadyDrawn.end());
    std::vector<std::size_t> unseen;
    std::vector<std::size_t> seen;
    unseen.reserve(context.entries.size());
    seen.reserve(context.entries.size());
    for (std::size_t index = 0; index < context.entries.size(); ++index) {
        if (drawn.count(participantId(context.entries[index])) > 0) {
            seen.push_back(index);
        } else {
            unseen.push_back(index);
        }
    }

    outcome.winners.reserve(wanted);
    outcome.indices.reserve(wanted);
    outcome.picks.reserve(wanted);

    for (std::size_t round = 0; round < wanted; ++round) {
        // 先耗尽未中签候选；不足时再从已中签候选里补（保持旧契约）。
        std::vector<std::size_t> &candidates = unseen.empty() ? seen : unseen;
        const auto slot = static_cast<std::size_t>(uniformBelow(random, candidates.size()));
        const std::size_t index = candidates[slot];
        appendPick(outcome, context, index, static_cast<std::int64_t>(slot),
                   static_cast<std::int64_t>(candidates.size()), 1, false);
        candidates.erase(candidates.begin() + static_cast<std::ptrdiff_t>(slot));
    }
    return outcome;
}

std::string NoRepeatStrategy::name() const
{
    return kNoRepeatName;
}

DrawStrategyKind NoRepeatStrategy::kind() const
{
    return DrawStrategyKind::NoRepeat;
}

DrawOutcome WeightedStrategy::select(const DrawContext &context, RandomSource &random) const
{
    DrawOutcome outcome = emptyOutcome(kind(), kWeightedName);
    const std::size_t wanted = wantedCount(context);
    if (wanted == 0) {
        return outcome;
    }

    // remaining 存原始下标；抽中后移除，下一轮按剩余项重建前缀和（无放回）。
    std::vector<std::size_t> remaining(context.entries.size());
    std::iota(remaining.begin(), remaining.end(), std::size_t{0});
    std::vector<std::size_t> positiveSlots;
    std::vector<Weight> positiveWeights;
    std::vector<Weight> prefix;
    positiveSlots.reserve(context.entries.size());
    positiveWeights.reserve(context.entries.size());
    prefix.reserve(context.entries.size());

    outcome.winners.reserve(wanted);
    outcome.indices.reserve(wanted);
    outcome.picks.reserve(wanted);

    for (std::size_t round = 0; round < wanted; ++round) {
        positiveSlots.clear();
        positiveWeights.clear();
        prefix.clear();
        Weight total = 0;
        // 只对 weight > 0 的剩余项建前缀和；单个权重先夹到 [0, kMaxWeightMilli]。
        for (const std::size_t index : remaining) {
            const Weight weight = std::clamp<Weight>(context.entries[index].weight, Weight{0}, kMaxWeightMilli);
            if (weight <= 0) {
                continue;
            }
            total = saturatedAdd(total, weight);
            positiveSlots.push_back(index);
            positiveWeights.push_back(weight);
            prefix.push_back(total);
        }

        if (positiveSlots.empty()) {
            // 剩余候选权重全为 0：本轮退回等概率，按等概率语义记录审计字段。
            const auto slot = static_cast<std::size_t>(uniformBelow(random, remaining.size()));
            const std::size_t index = remaining[slot];
            appendPick(outcome, context, index, static_cast<std::int64_t>(slot),
                       static_cast<std::int64_t>(remaining.size()), 1, true);
            remaining.erase(remaining.begin() + static_cast<std::ptrdiff_t>(slot));
            continue;
        }

        // r ∈ [1, total]；r 必落在最后一个前缀 total 之内，lower_bound 必命中。
        const std::uint64_t sample = uniformBelow(random, static_cast<std::uint64_t>(total));
        const Weight r = static_cast<Weight>(sample) + 1;
        const auto position = static_cast<std::size_t>(
            std::distance(prefix.begin(), std::lower_bound(prefix.begin(), prefix.end(), r)));
        const std::size_t index = positiveSlots[position];
        appendPick(outcome, context, index, r, total, positiveWeights[position], false);
        remaining.erase(std::find(remaining.begin(), remaining.end(), index));
    }
    return outcome;
}

std::string WeightedStrategy::name() const
{
    return kWeightedName;
}

DrawStrategyKind WeightedStrategy::kind() const
{
    return DrawStrategyKind::Weighted;
}

std::unique_ptr<DrawStrategy> makeDrawStrategy(DrawStrategyKind kind)
{
    switch (kind) {
    case DrawStrategyKind::NoRepeat:
        return std::make_unique<NoRepeatStrategy>();
    case DrawStrategyKind::Weighted:
        return std::make_unique<WeightedStrategy>();
    case DrawStrategyKind::Random:
        break;
    }
    // 未识别的枚举值一律按等概率处理，保证安全返回而不是崩溃。
    return std::make_unique<RandomStrategy>();
}

DrawEngine::DrawEngine(std::unique_ptr<RandomSource> random) : random_(std::move(random))
{
    if (!random_) {
        // 显式传入空指针时保底：仍然能抽，不会因解引用空指针崩溃。
        random_ = std::make_unique<SystemRandomSource>();
    }
}

DrawOutcome DrawEngine::draw(const std::vector<Participant> &pool, int count, DrawStrategyKind strategy)
{
    DrawStrategyKind effective = strategy;
    if (effective != DrawStrategyKind::Random && effective != DrawStrategyKind::NoRepeat &&
        effective != DrawStrategyKind::Weighted) {
        // 未知策略值（旧配置 / 非法枚举）按 Random 处理。
        effective = DrawStrategyKind::Random;
    }

    const std::unique_ptr<DrawStrategy> implementation = makeDrawStrategy(effective);
    DrawContext context;
    context.entries = pool;
    context.count = count;
    if (effective == DrawStrategyKind::NoRepeat) {
        context.alreadyDrawn = drawnHistory();
    }

    DrawOutcome outcome = implementation->select(context, *random_);
    if (effective == DrawStrategyKind::NoRepeat) {
        // 策略本身保持纯函数；NoRepeat 的已抽中状态由引擎写回内存集合，
        // backend 在事务失败时可用 setDrawnHistory 恢复到抽奖前的快照。
        for (const Participant &winner : outcome.winners) {
            drawnIds_.insert(participantId(winner));
        }
    }
    return outcome;
}

std::optional<std::string> DrawEngine::drawOne(const Roster &roster)
{
    const DrawOutcome outcome = draw(roster.enabledParticipants(), 1, DrawStrategyKind::Random);
    if (outcome.winners.empty()) {
        return std::nullopt;
    }
    return outcome.winners.front().name;
}

std::vector<std::string> DrawEngine::drawMultiple(const Roster &roster, std::size_t count)
{
    std::vector<std::string> winners;
    const std::vector<Participant> candidates = roster.enabledParticipants();
    // size_t → int 的窄化在超大请求下会变成负数（实现定义行为），先夹到 int 上限；
    // 再由 draw() 按候选人数量截断，保证“请求数大于人数时返回全部”的语义不变。
    const auto requested = static_cast<int>(
        std::min<std::size_t>(count, static_cast<std::size_t>(std::numeric_limits<int>::max())));
    const DrawOutcome outcome = draw(candidates, requested, DrawStrategyKind::Random);
    winners.reserve(outcome.winners.size());
    for (const Participant &winner : outcome.winners) {
        winners.push_back(winner.name);
    }
    return winners;
}

std::vector<std::vector<Participant>> DrawEngine::randomGroup(const std::vector<Participant> &pool,
                                                              int groupCount)
{
    std::vector<std::vector<Participant>> groups;
    if (groupCount <= 0 || pool.empty()) {
        return groups;
    }

    const auto groupTotal = std::min(static_cast<std::size_t>(groupCount), pool.size());
    std::vector<Participant> shuffled = pool;
    shuffleWith(*random_, shuffled);

    const std::size_t base = shuffled.size() / groupTotal;
    const std::size_t remainder = shuffled.size() % groupTotal;

    groups.resize(groupTotal);
    std::size_t cursor = 0;
    for (std::size_t group = 0; group < groupTotal; ++group) {
        const std::size_t size = base + (group < remainder ? 1 : 0);
        groups[group].assign(shuffled.begin() + static_cast<std::ptrdiff_t>(cursor),
                             shuffled.begin() + static_cast<std::ptrdiff_t>(cursor + size));
        cursor += size;
    }
    return groups;
}

std::vector<Participant> DrawEngine::randomSeat(const std::vector<Participant> &pool)
{
    std::vector<Participant> seats = pool;
    shuffleWith(*random_, seats);
    return seats;
}

void DrawEngine::clearDrawnHistory()
{
    drawnIds_.clear();
}

void DrawEngine::setDrawnHistory(const std::vector<std::string> &drawnIds)
{
    drawnIds_.clear();
    drawnIds_.reserve(drawnIds.size());
    for (const std::string &id : drawnIds) {
        drawnIds_.insert(id);
    }
}

std::vector<std::string> DrawEngine::drawnHistory() const
{
    std::vector<std::string> ids(drawnIds_.begin(), drawnIds_.end());
    std::sort(ids.begin(), ids.end());
    return ids;
}

bool DrawEngine::isDrawn(const Participant &participant) const
{
    return drawnIds_.count(participantId(participant)) > 0;
}

}  // namespace xieqian::core
