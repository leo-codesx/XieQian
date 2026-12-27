#include <catch2/catch_test_macros.hpp>

#include <algorithm>
#include <cmath>
#include <cstdint>
#include <initializer_list>
#include <memory>
#include <set>
#include <stdexcept>
#include <string>
#include <utility>
#include <vector>

#include "xieqian/core/draw/draw_engine.h"
#include "xieqian/core/roster/roster.h"

using xieqian::core::DrawContext;
using xieqian::core::DrawOutcome;
using xieqian::core::DrawPick;
using xieqian::core::DrawStrategy;
using xieqian::core::DrawStrategyKind;
using xieqian::core::NoRepeatStrategy;
using xieqian::core::Participant;
using xieqian::core::RandomSource;
using xieqian::core::RandomStrategy;
using xieqian::core::Weight;
using xieqian::core::WeightedStrategy;
using xieqian::core::kMaxWeightMilli;
using xieqian::core::kWeightScale;
using xieqian::core::makeDrawStrategy;

namespace {

static_assert(static_cast<int>(DrawStrategyKind::Random) == 0);
static_assert(static_cast<int>(DrawStrategyKind::NoRepeat) == 1);
static_assert(static_cast<int>(DrawStrategyKind::Weighted) == 2);

// 确定性 64 位随机源（SplitMix64）：同种子可复现，替代旧 mt19937_64 注入。
class SplitMix64Source final : public RandomSource
{
   public:
    explicit SplitMix64Source(std::uint64_t seed) : state_(seed) {}

    std::uint64_t nextUInt64() override
    {
        state_ += 0x9E3779B97F4A7C15ULL;
        std::uint64_t z = state_;
        z = (z ^ (z >> 30)) * 0xBF58476D1CE4E5B9ULL;
        z = (z ^ (z >> 27)) * 0x94D049BB133111EBULL;
        return z ^ (z >> 31);
    }

   private:
    std::uint64_t state_;
};

// 脚本化随机源：按给定序列逐个吐出；序列耗尽即抛异常（避免 uniformBelow 静默死循环）。
class SequenceSource final : public RandomSource
{
   public:
    explicit SequenceSource(std::vector<std::uint64_t> values) : values_(std::move(values)) {}

    std::uint64_t nextUInt64() override
    {
        if (position_ >= values_.size()) {
            throw std::runtime_error("SequenceSource exhausted");
        }
        return values_[position_++];
    }

    std::size_t calls() const
    {
        return position_;
    }

   private:
    std::vector<std::uint64_t> values_;
    std::size_t position_ = 0;
};

// 构造一个值 >= threshold 且 value % bound == sample 的原始随机值，
// 使 uniformBelow(bound) 经过拒绝采样后恰好返回 sample。
std::uint64_t rawValueForSample(std::uint64_t bound, std::uint64_t sample)
{
    const std::uint64_t threshold = (std::uint64_t{0} - bound) % bound;
    if (sample < threshold) {
        return sample + bound;
    }
    return sample;
}

std::vector<Participant> makeNamedPool(std::size_t size, Weight weight = kWeightScale)
{
    std::vector<Participant> pool;
    pool.reserve(size);
    for (std::size_t index = 0; index < size; ++index) {
        Participant participant;
        participant.name = "P" + std::to_string(index);
        participant.weight = weight;
        pool.push_back(participant);
    }
    return pool;
}

std::vector<Participant> makeWeightedPool(std::initializer_list<Weight> weights)
{
    std::vector<Participant> pool;
    pool.reserve(weights.size());
    std::size_t index = 0;
    for (const Weight weight : weights) {
        Participant participant;
        participant.name = "P" + std::to_string(index);
        participant.weight = weight;
        pool.push_back(participant);
        ++index;
    }
    return pool;
}

DrawContext makeContext(const std::vector<Participant> &pool, int count,
                        const std::vector<std::string> &alreadyDrawn = {})
{
    DrawContext context;
    context.entries = pool;
    context.alreadyDrawn = alreadyDrawn;
    context.count = count;
    return context;
}

std::set<std::string> nameSet(const std::vector<Participant> &participants)
{
    std::set<std::string> names;
    for (const Participant &participant : participants) {
        names.insert(participant.name);
    }
    return names;
}

void requirePick(const DrawPick &pick, std::size_t index, std::int64_t randomValue, std::int64_t totalWeight,
                 std::int64_t pickedWeight, bool fallback)
{
    REQUIRE(pick.index == index);
    REQUIRE(pick.randomValue == randomValue);
    REQUIRE(pick.totalWeight == totalWeight);
    REQUIRE(pick.pickedWeight == pickedWeight);
    REQUIRE(pick.fallback == fallback);
}

void requireOutcomeMetadata(const DrawOutcome &outcome, DrawStrategyKind kind, const char *name)
{
    REQUIRE(outcome.strategy == kind);
    REQUIRE(outcome.strategyName == name);
    REQUIRE(outcome.winners.size() == outcome.indices.size());
    REQUIRE(outcome.winners.size() == outcome.picks.size());
    for (std::size_t position = 0; position < outcome.picks.size(); ++position) {
        REQUIRE(outcome.picks[position].index == outcome.indices[position]);
    }
}

void requireContextUnchanged(const DrawContext &context, const DrawContext &snapshot)
{
    REQUIRE(context.count == snapshot.count);
    REQUIRE(context.alreadyDrawn == snapshot.alreadyDrawn);
    REQUIRE(context.entries.size() == snapshot.entries.size());
    for (std::size_t index = 0; index < context.entries.size(); ++index) {
        REQUIRE(context.entries[index].name == snapshot.entries[index].name);
        REQUIRE(context.entries[index].weight == snapshot.entries[index].weight);
        REQUIRE(context.entries[index].studentId == snapshot.entries[index].studentId);
        REQUIRE(context.entries[index].enabled == snapshot.entries[index].enabled);
    }
}

}  // namespace

TEST_CASE("Strategy enum values match the persisted QML mapping", "[draw][strategy]") {
    REQUIRE(static_cast<int>(DrawStrategyKind::Random) == 0);
    REQUIRE(static_cast<int>(DrawStrategyKind::NoRepeat) == 1);
    REQUIRE(static_cast<int>(DrawStrategyKind::Weighted) == 2);
}

TEST_CASE("Strategy factory maps kinds to names and implementations", "[draw][strategy]") {
    const auto random = makeDrawStrategy(DrawStrategyKind::Random);
    REQUIRE(random->kind() == DrawStrategyKind::Random);
    REQUIRE(random->name() == "random");
    REQUIRE(dynamic_cast<RandomStrategy *>(random.get()) != nullptr);

    const auto noRepeat = makeDrawStrategy(DrawStrategyKind::NoRepeat);
    REQUIRE(noRepeat->kind() == DrawStrategyKind::NoRepeat);
    REQUIRE(noRepeat->name() == "no_repeat");
    REQUIRE(dynamic_cast<NoRepeatStrategy *>(noRepeat.get()) != nullptr);

    const auto weighted = makeDrawStrategy(DrawStrategyKind::Weighted);
    REQUIRE(weighted->kind() == DrawStrategyKind::Weighted);
    REQUIRE(weighted->name() == "weighted");
    REQUIRE(dynamic_cast<WeightedStrategy *>(weighted.get()) != nullptr);

    // 未知枚举值按 Random 处理。
    const auto unknown = makeDrawStrategy(static_cast<DrawStrategyKind>(42));
    REQUIRE(unknown->kind() == DrawStrategyKind::Random);
    REQUIRE(unknown->name() == "random");
    REQUIRE(dynamic_cast<RandomStrategy *>(unknown.get()) != nullptr);
}

TEST_CASE("Built-in strategies report their own names and kinds", "[draw][strategy]") {
    const RandomStrategy random;
    REQUIRE(random.name() == "random");
    REQUIRE(random.kind() == DrawStrategyKind::Random);

    const NoRepeatStrategy noRepeat;
    REQUIRE(noRepeat.name() == "no_repeat");
    REQUIRE(noRepeat.kind() == DrawStrategyKind::NoRepeat);

    const WeightedStrategy weighted;
    REQUIRE(weighted.name() == "weighted");
    REQUIRE(weighted.kind() == DrawStrategyKind::Weighted);
}

TEST_CASE("Strategies return an empty outcome for empty contexts and non-positive counts", "[draw][strategy][edge]") {
    const std::vector<Participant> pool = makeNamedPool(3);
    const std::vector<DrawStrategyKind> kinds = {DrawStrategyKind::Random, DrawStrategyKind::NoRepeat,
                                                 DrawStrategyKind::Weighted};

    for (const DrawStrategyKind kind : kinds) {
        const auto strategy = makeDrawStrategy(kind);
        // 空序列源：若空 context 仍消耗随机数会直接抛异常。
        SequenceSource source({});

        for (const DrawContext &context :
             {makeContext(pool, 0), makeContext(pool, -1), makeContext({}, 3), makeContext({}, 0)}) {
            const DrawOutcome outcome = strategy->select(context, source);
            requireOutcomeMetadata(outcome, kind, strategy->name().c_str());
            REQUIRE(outcome.winners.empty());
            REQUIRE(outcome.indices.empty());
            REQUIRE(outcome.picks.empty());
        }
        REQUIRE(source.calls() == 0);
    }
}

TEST_CASE("RandomStrategy draws the requested count without replacement", "[draw][strategy][random]") {
    const RandomStrategy strategy;
    const std::vector<Participant> pool = makeNamedPool(5);
    SplitMix64Source source(2024);

    const DrawOutcome outcome = strategy.select(makeContext(pool, 3), source);
    requireOutcomeMetadata(outcome, DrawStrategyKind::Random, "random");
    REQUIRE(outcome.winners.size() == 3);
    REQUIRE(nameSet(outcome.winners).size() == 3);

    // 每轮 totalWeight 为当轮候选人数（5, 4, 3），randomValue 是 0-based 选中位置。
    REQUIRE(outcome.picks[0].totalWeight == 5);
    REQUIRE(outcome.picks[1].totalWeight == 4);
    REQUIRE(outcome.picks[2].totalWeight == 3);
    for (std::size_t round = 0; round < outcome.picks.size(); ++round) {
        const DrawPick &pick = outcome.picks[round];
        REQUIRE(pick.randomValue >= 0);
        REQUIRE(pick.randomValue < pick.totalWeight);
        REQUIRE(pick.pickedWeight == 1);
        REQUIRE_FALSE(pick.fallback);
        REQUIRE(pick.index < pool.size());
        REQUIRE(outcome.winners[round].name == pool[pick.index].name);
    }

    // 请求数超过池容量时返回整个池，每人恰好一次。
    const DrawOutcome all = strategy.select(makeContext(pool, 10), source);
    requireOutcomeMetadata(all, DrawStrategyKind::Random, "random");
    REQUIRE(all.winners.size() == pool.size());
    REQUIRE(nameSet(all.winners) == nameSet(pool));
    REQUIRE(all.picks[0].totalWeight == 5);
    REQUIRE(all.picks[4].totalWeight == 1);
    REQUIRE(all.picks[4].randomValue == 0);
}

TEST_CASE("RandomStrategy follows the injected random sequence", "[draw][strategy][random]") {
    const RandomStrategy strategy;
    const std::vector<Participant> pool = makeNamedPool(4);

    // 第 1 轮 bound=4 选中位置 2 → P2；第 2 轮 bound=3 选中位置 1 → P1；第 3 轮 bound=2 选中位置 1 → P3。
    SequenceSource source({rawValueForSample(4, 2), rawValueForSample(3, 1), rawValueForSample(2, 1)});
    const DrawOutcome outcome = strategy.select(makeContext(pool, 3), source);

    REQUIRE(outcome.indices == std::vector<std::size_t>{2, 1, 3});
    REQUIRE(outcome.winners.size() == 3);
    requirePick(outcome.picks[0], 2, 2, 4, 1, false);
    requirePick(outcome.picks[1], 1, 1, 3, 1, false);
    requirePick(outcome.picks[2], 3, 1, 2, 1, false);
    REQUIRE(source.calls() == 3);
}

TEST_CASE("RandomStrategy ignores alreadyDrawn and keeps the same sequence", "[draw][strategy][random]") {
    const RandomStrategy strategy;
    const std::vector<Participant> pool = makeNamedPool(4);
    const std::vector<std::string> drawn = {"P0", "P1", "P2", "P3"};

    SequenceSource withHistorySource({rawValueForSample(4, 0), rawValueForSample(3, 0)});
    const DrawOutcome withHistory = strategy.select(makeContext(pool, 2, drawn), withHistorySource);

    SequenceSource withoutHistorySource({rawValueForSample(4, 0), rawValueForSample(3, 0)});
    const DrawOutcome withoutHistory = strategy.select(makeContext(pool, 2), withoutHistorySource);

    REQUIRE(withHistory.indices == std::vector<std::size_t>{0, 1});
    REQUIRE(withHistory.indices == withoutHistory.indices);
    REQUIRE(withHistorySource.calls() == 2);
    REQUIRE(withoutHistorySource.calls() == 2);
}

TEST_CASE("RandomStrategy is pure and reproducible", "[draw][strategy][random]") {
    const RandomStrategy strategy;
    const std::vector<Participant> pool = makeNamedPool(6);
    DrawContext context = makeContext(pool, 4, {"P0", "P2"});
    const DrawContext snapshot = context;

    SequenceSource firstSource({rawValueForSample(6, 3), rawValueForSample(5, 1), rawValueForSample(4, 2),
                                rawValueForSample(3, 0)});
    const DrawOutcome first = strategy.select(context, firstSource);
    requireContextUnchanged(context, snapshot);

    SequenceSource secondSource({rawValueForSample(6, 3), rawValueForSample(5, 1), rawValueForSample(4, 2),
                                 rawValueForSample(3, 0)});
    const DrawOutcome second = strategy.select(context, secondSource);
    requireContextUnchanged(context, snapshot);

    REQUIRE(first.indices == second.indices);
    REQUIRE(first.picks.size() == second.picks.size());
    for (std::size_t index = 0; index < first.picks.size(); ++index) {
        REQUIRE(first.picks[index].index == second.picks[index].index);
        REQUIRE(first.picks[index].randomValue == second.picks[index].randomValue);
        REQUIRE(first.picks[index].totalWeight == second.picks[index].totalWeight);
    }
}

TEST_CASE("RandomStrategy is uniform over a large deterministic sample", "[draw][strategy][random]") {
    const RandomStrategy strategy;
    const std::vector<Participant> pool = makeNamedPool(3);
    const DrawContext context = makeContext(pool, 1);
    SplitMix64Source source(0xBADC0DEULL);

    constexpr std::size_t kRounds = 120000;
    std::vector<std::size_t> counts(pool.size(), 0);
    for (std::size_t round = 0; round < kRounds; ++round) {
        const DrawOutcome outcome = strategy.select(context, source);
        REQUIRE(outcome.indices.size() == 1);
        ++counts[outcome.indices.front()];
    }

    const double expected = static_cast<double>(kRounds) / static_cast<double>(pool.size());
    for (const std::size_t count : counts) {
        // 期望 40000，σ≈163；容差 2400 约 15σ。
        REQUIRE(std::abs(static_cast<double>(count) - expected) <= 2400.0);
    }
}

TEST_CASE("NoRepeatStrategy draws unseen participants before already-drawn ones", "[draw][strategy][norepeat]") {
    const NoRepeatStrategy strategy;
    const std::vector<Participant> pool = makeNamedPool(5);
    const std::vector<std::string> alreadyDrawn = {"P1", "P3"};

    // unseen=[P0,P2,P4], seen=[P1,P3]：
    // 第 1 轮 bound=3 选中位置 1 → P2；第 2 轮 bound=2 选中位置 1 → P4；
    // 第 3 轮 bound=1 无随机消耗 → P0；第 4 轮 unseen 耗尽，bound=2 选中位置 0 → P1。
    SequenceSource source({rawValueForSample(3, 1), rawValueForSample(2, 1), rawValueForSample(2, 0)});
    const DrawOutcome outcome = strategy.select(makeContext(pool, 4, alreadyDrawn), source);

    requireOutcomeMetadata(outcome, DrawStrategyKind::NoRepeat, "no_repeat");
    REQUIRE(outcome.indices == std::vector<std::size_t>{2, 4, 0, 1});
    requirePick(outcome.picks[0], 2, 1, 3, 1, false);
    requirePick(outcome.picks[1], 4, 1, 2, 1, false);
    requirePick(outcome.picks[2], 0, 0, 1, 1, false);
    requirePick(outcome.picks[3], 1, 0, 2, 1, false);
    REQUIRE(source.calls() == 3);
}

TEST_CASE("NoRepeatStrategy exhausts the pool and then repeats drawn candidates", "[draw][strategy][norepeat]") {
    const NoRepeatStrategy strategy;
    const std::vector<Participant> pool = makeNamedPool(3);
    const std::vector<std::string> allDrawn = {"P0", "P1", "P2"};

    // 全部候选都已抽中：仍从 seen 中无放回抽 2 人。
    SequenceSource source({rawValueForSample(3, 2), rawValueForSample(2, 0)});
    const DrawOutcome outcome = strategy.select(makeContext(pool, 2, allDrawn), source);
    REQUIRE(outcome.indices == std::vector<std::size_t>{2, 0});
    requirePick(outcome.picks[0], 2, 2, 3, 1, false);
    requirePick(outcome.picks[1], 0, 0, 2, 1, false);
    REQUIRE(source.calls() == 2);

    // 请求数超过池容量：整池每人恰好一次。
    SplitMix64Source generousSource(7);
    const DrawOutcome all = strategy.select(makeContext(pool, 10, allDrawn), generousSource);
    REQUIRE(all.winners.size() == pool.size());
    REQUIRE(nameSet(all.winners) == nameSet(pool));
    REQUIRE(all.picks[0].totalWeight == 3);
    REQUIRE(all.picks[2].totalWeight == 1);
}

TEST_CASE("NoRepeatStrategy fills the request with drawn candidates only after unseen run out",
          "[draw][strategy][norepeat]") {
    const NoRepeatStrategy strategy;
    const std::vector<Participant> pool = makeNamedPool(5);
    const std::vector<std::string> alreadyDrawn = {"P0", "P4"};
    SplitMix64Source source(99);

    const DrawOutcome outcome = strategy.select(makeContext(pool, 5, alreadyDrawn), source);
    REQUIRE(outcome.winners.size() == 5);
    REQUIRE(nameSet(outcome.winners) == nameSet(pool));

    // 前 3 名必须全部来自未抽中的 {P1,P2,P3}，后 2 名才是已抽中的 {P0,P4}。
    const std::set<std::string> unseen = {"P1", "P2", "P3"};
    const std::set<std::string> seen = {"P0", "P4"};
    std::set<std::string> firstThree;
    std::set<std::string> lastTwo;
    for (std::size_t index = 0; index < outcome.winners.size(); ++index) {
        (index < 3 ? firstThree : lastTwo).insert(outcome.winners[index].name);
    }
    REQUIRE(firstThree == unseen);
    REQUIRE(lastTwo == seen);
    REQUIRE(outcome.picks[0].totalWeight == 3);
    REQUIRE(outcome.picks[1].totalWeight == 2);
    REQUIRE(outcome.picks[2].totalWeight == 1);
    REQUIRE(outcome.picks[3].totalWeight == 2);
    REQUIRE(outcome.picks[4].totalWeight == 1);
}

TEST_CASE("NoRepeatStrategy treats alreadyDrawn as an unordered set", "[draw][strategy][norepeat]") {
    const NoRepeatStrategy strategy;
    const std::vector<Participant> pool = makeNamedPool(4);

    SequenceSource firstSource({rawValueForSample(2, 1), rawValueForSample(2, 0)});
    const DrawOutcome first = strategy.select(makeContext(pool, 2, {"P0", "P2"}), firstSource);

    SequenceSource secondSource({rawValueForSample(2, 1), rawValueForSample(2, 0)});
    const DrawOutcome second = strategy.select(makeContext(pool, 2, {"P2", "P0"}), secondSource);

    REQUIRE(first.indices == second.indices);
    REQUIRE(first.indices == std::vector<std::size_t>{3, 1});
}

TEST_CASE("NoRepeatStrategy is pure and reproducible", "[draw][strategy][norepeat]") {
    const NoRepeatStrategy strategy;
    const std::vector<Participant> pool = makeNamedPool(6);
    DrawContext context = makeContext(pool, 3, {"P0", "P3"});
    const DrawContext snapshot = context;

    SequenceSource firstSource({rawValueForSample(4, 2), rawValueForSample(3, 0), rawValueForSample(2, 1)});
    const DrawOutcome first = strategy.select(context, firstSource);
    requireContextUnchanged(context, snapshot);

    SequenceSource secondSource({rawValueForSample(4, 2), rawValueForSample(3, 0), rawValueForSample(2, 1)});
    const DrawOutcome second = strategy.select(context, secondSource);
    requireContextUnchanged(context, snapshot);

    REQUIRE(first.indices == second.indices);
    REQUIRE(first.winners.size() == 3);
    for (std::size_t index = 0; index < first.picks.size(); ++index) {
        REQUIRE(first.picks[index].index == second.picks[index].index);
        REQUIRE(first.picks[index].randomValue == second.picks[index].randomValue);
        REQUIRE(first.picks[index].totalWeight == second.picks[index].totalWeight);
    }
}

TEST_CASE("WeightedStrategy hits every prefix boundary for unit weights", "[draw][strategy][weighted]") {
    const WeightedStrategy strategy;
    const std::vector<Participant> pool = makeWeightedPool({1, 1, 1});

    for (std::uint64_t sample = 0; sample < 3; ++sample) {
        SequenceSource source({rawValueForSample(3, sample)});
        const DrawOutcome outcome = strategy.select(makeContext(pool, 1), source);
        requireOutcomeMetadata(outcome, DrawStrategyKind::Weighted, "weighted");
        REQUIRE(outcome.indices == std::vector<std::size_t>{static_cast<std::size_t>(sample)});
        requirePick(outcome.picks[0], static_cast<std::size_t>(sample),
                    static_cast<std::int64_t>(sample + 1), 3, 1, false);
        REQUIRE(source.calls() == 1);
    }

    // 无放回连续抽取：prefix 每轮重建。
    SequenceSource source({rawValueForSample(3, 0), rawValueForSample(2, 0)});
    const DrawOutcome all = strategy.select(makeContext(pool, 3), source);
    REQUIRE(all.indices == std::vector<std::size_t>{0, 1, 2});
    requirePick(all.picks[0], 0, 1, 3, 1, false);
    requirePick(all.picks[1], 1, 1, 2, 1, false);
    // 最后一轮 totalWeight=1：r ∈ [1, 1]，所以 randomValue 是 1 而不是 0。
    requirePick(all.picks[2], 2, 1, 1, 1, false);
    REQUIRE(source.calls() == 2);
}

TEST_CASE("WeightedStrategy honours a weight of 1 next to the maximum weight", "[draw][strategy][weighted]") {
    const WeightedStrategy strategy;
    const std::vector<Participant> pool = makeWeightedPool({1, kMaxWeightMilli});
    constexpr std::int64_t kTotal = static_cast<std::int64_t>(kMaxWeightMilli) + 1;

    struct Case {
        std::uint64_t sample;
        std::size_t index;
        std::int64_t randomValue;
        std::int64_t pickedWeight;
    };
    const std::vector<Case> cases = {
        {0, 0, 1, 1},                                     // r=1 落在权重 1 的区间
        {1, 1, 2, kMaxWeightMilli},                       // r=2 越过第一段前缀
        {static_cast<std::uint64_t>(kMaxWeightMilli) - 1, 1, kMaxWeightMilli, kMaxWeightMilli},
        {static_cast<std::uint64_t>(kMaxWeightMilli), 1, kTotal, kMaxWeightMilli},  // r=total 边界
    };

    for (const Case &item : cases) {
        SequenceSource source({rawValueForSample(static_cast<std::uint64_t>(kTotal), item.sample)});
        const DrawOutcome outcome = strategy.select(makeContext(pool, 1), source);
        REQUIRE(outcome.indices == std::vector<std::size_t>{item.index});
        requirePick(outcome.picks[0], item.index, item.randomValue, kTotal, item.pickedWeight, false);
        REQUIRE(source.calls() == 1);
    }

    // 第一轮抽中权重 1 的条目后，第二轮只按剩余权重 1000000 采样。
    SequenceSource source({rawValueForSample(static_cast<std::uint64_t>(kTotal), 0),
                           rawValueForSample(static_cast<std::uint64_t>(kMaxWeightMilli),
                                             static_cast<std::uint64_t>(kMaxWeightMilli) - 1)});
    const DrawOutcome two = strategy.select(makeContext(pool, 2), source);
    REQUIRE(two.indices == std::vector<std::size_t>{0, 1});
    requirePick(two.picks[0], 0, 1, kTotal, 1, false);
    requirePick(two.picks[1], 1, kMaxWeightMilli, kMaxWeightMilli, kMaxWeightMilli, false);
    REQUIRE(source.calls() == 2);
}

TEST_CASE("WeightedStrategy finds boundaries between maximum-weight entries", "[draw][strategy][weighted]") {
    const WeightedStrategy strategy;
    const std::vector<Participant> pool = makeWeightedPool({kMaxWeightMilli, kMaxWeightMilli});
    constexpr std::int64_t kTotal = static_cast<std::int64_t>(kMaxWeightMilli) * 2;

    struct Case {
        std::uint64_t sample;
        std::size_t index;
        std::int64_t randomValue;
    };
    const std::vector<Case> cases = {
        {0, 0, 1},
        {static_cast<std::uint64_t>(kMaxWeightMilli) - 1, 0, kMaxWeightMilli},  // r=prefix[0] 命中第一段
        {static_cast<std::uint64_t>(kMaxWeightMilli), 1, static_cast<std::int64_t>(kMaxWeightMilli) + 1},
        {static_cast<std::uint64_t>(kTotal) - 1, 1, kTotal},  // r=total 命中最后一段
    };

    for (const Case &item : cases) {
        SequenceSource source({rawValueForSample(static_cast<std::uint64_t>(kTotal), item.sample)});
        const DrawOutcome outcome = strategy.select(makeContext(pool, 1), source);
        REQUIRE(outcome.indices == std::vector<std::size_t>{item.index});
        requirePick(outcome.picks[0], item.index, item.randomValue, kTotal, kMaxWeightMilli, false);
        REQUIRE(source.calls() == 1);
    }
}

TEST_CASE("WeightedStrategy clamps individual weights before building the prefix", "[draw][strategy][weighted]") {
    const WeightedStrategy strategy;
    // 超过上限 → 1000000；负数 / 0 → 0；2500 原样；总权重 = 1002500。
    const std::vector<Participant> pool = makeWeightedPool({kMaxWeightMilli + 99999, -5, 0, 2500});
    constexpr std::int64_t kTotal = static_cast<std::int64_t>(kMaxWeightMilli) + 2500;

    // 轮 1：r=1000000 → 权重被夹紧的 P0；轮 2：r=1 → P3；
    // 轮 3：仅剩 P1/P2 且权重全 0 → 兜底等概率选中位置 1 → P2；
    // 轮 4：只剩 P1 → 兜底选中位置 0 → P1。
    SequenceSource source({rawValueForSample(static_cast<std::uint64_t>(kTotal), 999999),
                           rawValueForSample(2500, 0), rawValueForSample(2, 1)});
    const DrawOutcome outcome = strategy.select(makeContext(pool, 4), source);

    REQUIRE(outcome.indices == std::vector<std::size_t>{0, 3, 2, 1});
    requirePick(outcome.picks[0], 0, 1000000, kTotal, kMaxWeightMilli, false);
    requirePick(outcome.picks[1], 3, 1, 2500, 2500, false);
    requirePick(outcome.picks[2], 2, 1, 2, 1, true);
    requirePick(outcome.picks[3], 1, 0, 1, 1, true);
    REQUIRE(source.calls() == 3);
}

TEST_CASE("WeightedStrategy skips zero-weight entries while positive weights remain", "[draw][strategy][weighted]") {
    const WeightedStrategy strategy;
    const std::vector<Participant> pool = makeWeightedPool({1000, 0, 300, 500, 700});

    // 抽 4 人：4 个正权重条目全部命中，0 权重条目被跳过。
    {
        SplitMix64Source source(11);
        const DrawOutcome outcome = strategy.select(makeContext(pool, 4), source);
        REQUIRE(outcome.winners.size() == 4);
        REQUIRE(outcome.picks[0].totalWeight == 2500);
        std::set<std::size_t> indices(outcome.indices.begin(), outcome.indices.end());
        REQUIRE(indices == std::set<std::size_t>{0, 2, 3, 4});
        for (const DrawPick &pick : outcome.picks) {
            REQUIRE_FALSE(pick.fallback);
            REQUIRE(pick.index != 1);
        }
    }

    // 抽 5 人：正权重全部抽完后，最后一轮才兜底抽中 0 权重的 P1。
    {
        SplitMix64Source source(11);
        const DrawOutcome outcome = strategy.select(makeContext(pool, 5), source);
        REQUIRE(outcome.winners.size() == 5);
        REQUIRE(nameSet(outcome.winners).size() == 5);
        REQUIRE(outcome.picks[4].fallback);
        REQUIRE(outcome.picks[4].index == 1);
        requirePick(outcome.picks[4], 1, 0, 1, 1, true);
        for (std::size_t round = 0; round < 4; ++round) {
            REQUIRE_FALSE(outcome.picks[round].fallback);
        }
    }
}

TEST_CASE("WeightedStrategy falls back to uniform only after positive weights are exhausted",
          "[draw][strategy][weighted]") {
    const WeightedStrategy strategy;
    const std::vector<Participant> pool = makeWeightedPool({0, 0, 500});

    SequenceSource source({rawValueForSample(500, 0), rawValueForSample(2, 1)});
    const DrawOutcome outcome = strategy.select(makeContext(pool, 3), source);

    REQUIRE(outcome.indices == std::vector<std::size_t>{2, 1, 0});
    requirePick(outcome.picks[0], 2, 1, 500, 500, false);
    requirePick(outcome.picks[1], 1, 1, 2, 1, true);
    requirePick(outcome.picks[2], 0, 0, 1, 1, true);
    REQUIRE(source.calls() == 2);
}

TEST_CASE("WeightedStrategy falls back to uniform when every weight is zero", "[draw][strategy][weighted]") {
    const WeightedStrategy strategy;
    const std::vector<Participant> pool = makeWeightedPool({0, 0, 0, 0});

    // 兜底按等概率语义记录：randomValue 为 0-based 位置，totalWeight 为当轮候选人数。
    SequenceSource source({rawValueForSample(4, 2), rawValueForSample(3, 1), rawValueForSample(2, 1)});
    const DrawOutcome outcome = strategy.select(makeContext(pool, 4), source);

    REQUIRE(outcome.indices == std::vector<std::size_t>{2, 1, 3, 0});
    requirePick(outcome.picks[0], 2, 2, 4, 1, true);
    requirePick(outcome.picks[1], 1, 1, 3, 1, true);
    requirePick(outcome.picks[2], 3, 1, 2, 1, true);
    requirePick(outcome.picks[3], 0, 0, 1, 1, true);
    REQUIRE(source.calls() == 3);
}

TEST_CASE("WeightedStrategy is pure and reproducible", "[draw][strategy][weighted]") {
    const WeightedStrategy strategy;
    const std::vector<Participant> pool = makeWeightedPool({1, 3, 6});
    DrawContext context = makeContext(pool, 2);
    const DrawContext snapshot = context;

    SequenceSource firstSource({rawValueForSample(10, 4), rawValueForSample(9, 2)});
    const DrawOutcome first = strategy.select(context, firstSource);
    requireContextUnchanged(context, snapshot);

    SequenceSource secondSource({rawValueForSample(10, 4), rawValueForSample(9, 2)});
    const DrawOutcome second = strategy.select(context, secondSource);
    requireContextUnchanged(context, snapshot);

    REQUIRE(first.indices == second.indices);
    REQUIRE(first.picks.size() == 2);
    for (std::size_t index = 0; index < first.picks.size(); ++index) {
        REQUIRE(first.picks[index].index == second.picks[index].index);
        REQUIRE(first.picks[index].randomValue == second.picks[index].randomValue);
        REQUIRE(first.picks[index].totalWeight == second.picks[index].totalWeight);
        REQUIRE(first.picks[index].pickedWeight == second.picks[index].pickedWeight);
    }
}

TEST_CASE("WeightedStrategy reports audit invariants across random draws", "[draw][strategy][weighted]") {
    const WeightedStrategy strategy;
    const std::vector<Participant> pool = makeWeightedPool({1000, 2500, 0, 7000, 150});
    SplitMix64Source source(0xFEEDULL);

    for (int round = 0; round < 500; ++round) {
        const DrawOutcome outcome = strategy.select(makeContext(pool, 4), source);
        REQUIRE(outcome.winners.size() == 4);
        REQUIRE(nameSet(outcome.winners).size() == 4);
        REQUIRE(outcome.picks[0].totalWeight == 10650);

        std::set<std::size_t> indices;
        for (const DrawPick &pick : outcome.picks) {
            REQUIRE(pick.index < pool.size());
            indices.insert(pick.index);
            // 4 个正权重条目刚好抽完，0 权重条目 P2 不应在本轮出现。
            REQUIRE(pick.index != 2);
            if (pick.fallback) {
                REQUIRE(pick.randomValue >= 0);
                REQUIRE(pick.randomValue < pick.totalWeight);
                REQUIRE(pick.pickedWeight == 1);
            } else {
                REQUIRE(pick.randomValue >= 1);
                REQUIRE(pick.randomValue <= pick.totalWeight);
                REQUIRE(pick.pickedWeight == pool[pick.index].weight);
                REQUIRE(pick.pickedWeight > 0);
                REQUIRE(pick.pickedWeight <= kMaxWeightMilli);
            }
        }
        REQUIRE(indices.size() == 4);
    }
}

TEST_CASE("WeightedStrategy frequency matches weight / totalWeight over 1M draws",
          "[draw][strategy][weighted][statistics]") {
    const WeightedStrategy strategy;
    // 权重 1:3:6，理论概率 0.1 / 0.3 / 0.6。
    const std::vector<Participant> pool = makeWeightedPool({1, 3, 6});
    const DrawContext context = makeContext(pool, 1);
    SplitMix64Source source(0x5EED1234ULL);

    constexpr std::size_t kRounds = 1000000;
    std::vector<std::size_t> counts(pool.size(), 0);
    bool invariantsHold = true;
    for (std::size_t round = 0; round < kRounds; ++round) {
        const DrawOutcome outcome = strategy.select(context, source);
        if (outcome.winners.size() != 1 || outcome.indices.size() != 1 || outcome.picks.size() != 1) {
            invariantsHold = false;
            break;
        }
        const DrawPick &pick = outcome.picks.front();
        invariantsHold = invariantsHold && !pick.fallback && pick.totalWeight == 10 && pick.randomValue >= 1 &&
                         pick.randomValue <= 10 && pick.pickedWeight == pool[pick.index].weight;
        ++counts[outcome.indices.front()];
    }
    REQUIRE(invariantsHold);

    const std::vector<double> expected = {0.1, 0.3, 0.6};
    // 100 万次下单比例 σ：p=0.1 约 0.00030，p=0.6 约 0.00049；容差 0.004 约 8σ~13σ。
    for (std::size_t index = 0; index < counts.size(); ++index) {
        const double observed = static_cast<double>(counts[index]) / static_cast<double>(kRounds);
        REQUIRE(std::abs(observed - expected[index]) <= 0.004);
    }
}

TEST_CASE("WeightedStrategy honours an extreme 1:999 weight ratio over 200k draws",
          "[draw][strategy][weighted][statistics]") {
    const WeightedStrategy strategy;
    const std::vector<Participant> pool = makeWeightedPool({1, 999});
    const DrawContext context = makeContext(pool, 1);
    SplitMix64Source source(0xA11CEULL);

    constexpr std::size_t kRounds = 200000;
    std::size_t lightWins = 0;
    bool invariantsHold = true;
    for (std::size_t round = 0; round < kRounds; ++round) {
        const DrawOutcome outcome = strategy.select(context, source);
        const DrawPick &pick = outcome.picks.front();
        invariantsHold = invariantsHold && pick.totalWeight == 1000 && pick.randomValue >= 1 &&
                         pick.randomValue <= 1000 && !pick.fallback;
        if (outcome.indices.front() == 0) {
            ++lightWins;
        }
    }
    REQUIRE(invariantsHold);

    // 理论概率 0.001 → 期望 200 次；二项分布 σ≈14.1，[100, 300] 约 ±7σ。
    REQUIRE(lightWins >= 100);
    REQUIRE(lightWins <= 300);
}
