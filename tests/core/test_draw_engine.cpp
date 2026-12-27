#include <catch2/catch_test_macros.hpp>

#include <algorithm>
#include <cmath>
#include <cstdint>
#include <limits>
#include <memory>
#include <set>
#include <stdexcept>
#include <string>
#include <utility>
#include <vector>

#include "xieqian/core/draw/draw_engine.h"
#include "xieqian/core/roster/roster.h"

using xieqian::core::DrawContext;
using xieqian::core::DrawEngine;
using xieqian::core::DrawOutcome;
using xieqian::core::DrawStrategyKind;
using xieqian::core::Participant;
using xieqian::core::RandomSource;
using xieqian::core::Roster;
using xieqian::core::Weight;
using xieqian::core::uniformBelow;

namespace {

// 静态契约：旧浮点权重 / 动态权重入口必须已从 DrawEngine 移除。
template <typename T>
concept HasDrawWithWeights = requires(T &engine, const std::vector<Participant> &pool, int count,
                                      const std::vector<double> &weights) {
    engine.drawWithWeights(pool, count, weights);
};

template <typename T>
concept HasSetDynamicWeights = requires(T &engine) { engine.setDynamicWeights(true); };

template <typename T>
concept HasDynamicWeightsGetter = requires(const T &engine) { engine.dynamicWeights(); };

static_assert(!HasDrawWithWeights<DrawEngine>);
static_assert(!HasSetDynamicWeights<DrawEngine>);
static_assert(!HasDynamicWeightsGetter<DrawEngine>);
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

DrawEngine makeEngine(std::uint64_t seed = 2024)
{
    return DrawEngine(std::make_unique<SplitMix64Source>(seed));
}

// 构造一个值 >= threshold 且 value % bound == sample 的原始随机值，
// 用于脚本化验证 uniformBelow 的接受区间与返回值。
std::uint64_t rawValueForSample(std::uint64_t bound, std::uint64_t sample)
{
    const std::uint64_t threshold = (std::uint64_t{0} - bound) % bound;
    if (sample < threshold) {
        return sample + bound;
    }
    return sample;
}

std::vector<Participant> makePool(std::size_t size)
{
    std::vector<Participant> pool;
    pool.reserve(size);
    for (std::size_t index = 0; index < size; ++index) {
        Participant participant;
        participant.name = "P" + std::to_string(index);
        participant.studentId = "2024" + std::to_string(100 + index);
        participant.weight = static_cast<Weight>(1000 + index * 250);
        pool.push_back(participant);
    }
    return pool;
}

std::set<std::string> nameSet(const std::vector<Participant> &participants)
{
    std::set<std::string> names;
    for (const Participant &participant : participants) {
        names.insert(participant.name);
    }
    return names;
}

bool allNamesUnique(const std::vector<Participant> &participants)
{
    return nameSet(participants).size() == participants.size();
}

std::string expectedStrategyName(DrawStrategyKind kind)
{
    switch (kind) {
    case DrawStrategyKind::Random:
        return "random";
    case DrawStrategyKind::NoRepeat:
        return "no_repeat";
    case DrawStrategyKind::Weighted:
        return "weighted";
    }
    return {};
}

void requireConsistentOutcome(const DrawOutcome &outcome, const std::vector<Participant> &pool)
{
    REQUIRE(outcome.winners.size() == outcome.indices.size());
    REQUIRE(outcome.winners.size() == outcome.picks.size());
    for (std::size_t index = 0; index < outcome.winners.size(); ++index) {
        REQUIRE(outcome.indices[index] < pool.size());
        REQUIRE(outcome.picks[index].index == outcome.indices[index]);
        REQUIRE(outcome.winners[index].name == pool[outcome.indices[index]].name);
        REQUIRE(outcome.winners[index].studentId == pool[outcome.indices[index]].studentId);
        REQUIRE(outcome.winners[index].weight == pool[outcome.indices[index]].weight);
    }
}

}  // namespace

TEST_CASE("uniformBelow returns zero for bounds 0 and 1 without consuming randomness", "[draw][random]") {
    SequenceSource source({});
    REQUIRE(uniformBelow(source, 0) == 0);
    REQUIRE(uniformBelow(source, 1) == 0);
    REQUIRE(source.calls() == 0);
}

TEST_CASE("uniformBelow rejects values below the modulo threshold", "[draw][random]") {
    // bound=10：threshold = (0-10)%10 = 6，0/1/5 必须被丢弃，6 与 17 被接受。
    {
        SequenceSource source({0, 1, 5, 6, 17});
        REQUIRE(uniformBelow(source, 10) == 6);
        REQUIRE(uniformBelow(source, 10) == 7);
        REQUIRE(source.calls() == 5);
    }
    // bound=6：threshold = (0-6)%6 = 4，0..3 被丢弃，4..9 依次得到 4,5,0,1,2,3。
    {
        SequenceSource source({0, 1, 2, 3, 4, 5, 6, 7, 8, 9});
        const std::vector<std::uint64_t> expected = {4, 5, 0, 1, 2, 3};
        for (const std::uint64_t value : expected) {
            REQUIRE(uniformBelow(source, 6) == value);
        }
        REQUIRE(source.calls() == 10);
    }
    // 连续多个被拒绝的值也必须继续采样，而不是直接取模。
    {
        SequenceSource source({0, 1, 2, 3, 4, 5, 10});
        REQUIRE(uniformBelow(source, 10) == 0);  // 丢弃 0..5，接受 10 → 10 % 10 = 0
        REQUIRE(source.calls() == 7);
    }
}

TEST_CASE("uniformBelow handles large bounds at the rejection threshold", "[draw][random]") {
    const std::vector<std::uint64_t> bounds = {
        2,
        3,
        5,
        6,
        7,
        10,
        11,
        1000,
        1000000007ULL,
        (std::uint64_t{1} << 63),
        (std::uint64_t{1} << 63) + 1,
        std::numeric_limits<std::uint64_t>::max(),
    };

    for (const std::uint64_t bound : bounds) {
        const std::uint64_t threshold = (std::uint64_t{0} - bound) % bound;
        REQUIRE(threshold < bound);

        std::vector<std::uint64_t> values;
        if (threshold > 0) {
            values.push_back(threshold - 1);  // 必须被拒绝
            values.push_back(threshold);      // 接受边界：threshold % bound
        } else {
            values.push_back(0);  // threshold=0 时任何值都接受
        }
        values.push_back(std::numeric_limits<std::uint64_t>::max());
        SequenceSource source(values);

        const std::uint64_t first = uniformBelow(source, bound);
        REQUIRE(first == threshold % bound);
        REQUIRE(first < bound);
        REQUIRE(source.calls() == (threshold > 0 ? 2u : 1u));

        const std::uint64_t second = uniformBelow(source, bound);
        REQUIRE(second == std::numeric_limits<std::uint64_t>::max() % bound);
        REQUIRE(second < bound);
        REQUIRE(source.calls() == values.size());
    }
}

TEST_CASE("uniformBelow is uniform over a large deterministic sample", "[draw][random]") {
    SplitMix64Source source(0xC0FFEEULL);
    constexpr std::size_t kSamples = 120000;
    const std::vector<std::uint64_t> bounds = {3, 6, 7, 10};

    for (const std::uint64_t bound : bounds) {
        std::vector<std::size_t> counts(static_cast<std::size_t>(bound), 0);
        for (std::size_t sample = 0; sample < kSamples; ++sample) {
            const std::uint64_t value = uniformBelow(source, bound);
            REQUIRE(value < bound);
            ++counts[static_cast<std::size_t>(value)];
        }

        // 期望 120000/bound；相对容差 6%（对 bound=10 约 7σ，对 bound=3 约 15σ）。
        const double expected = static_cast<double>(kSamples) / static_cast<double>(bound);
        for (const std::size_t count : counts) {
            REQUIRE(std::abs(static_cast<double>(count) - expected) <= expected * 0.06);
        }
    }
}

TEST_CASE("Default DrawEngine draws a valid candidate through the system random source", "[draw]") {
    DrawEngine engine;
    Roster roster;
    roster.add("苏婉宁");
    roster.add("林砚舟");

    const auto winner = engine.drawOne(roster);
    REQUIRE(winner.has_value());
    REQUIRE((*winner == "苏婉宁" || *winner == "林砚舟"));

    const std::vector<Participant> pool = roster.enabledParticipants();
    const DrawOutcome outcome = engine.draw(pool, 2, DrawStrategyKind::Random);
    REQUIRE(outcome.winners.size() == 2);
    REQUIRE(allNamesUnique(outcome.winners));
    REQUIRE(outcome.strategy == DrawStrategyKind::Random);
    REQUIRE(outcome.strategyName == "random");
    requireConsistentOutcome(outcome, pool);
}

TEST_CASE("A null random source still yields a working engine", "[draw][edge]") {
    DrawEngine engine(std::unique_ptr<RandomSource>{});
    Roster roster;
    roster.add("苏婉宁");

    const auto winner = engine.drawOne(roster);
    REQUIRE(winner.has_value());
    REQUIRE(*winner == "苏婉宁");
}

TEST_CASE("Empty roster yields no winner", "[draw]") {
    DrawEngine engine = makeEngine();
    Roster roster;

    REQUIRE_FALSE(engine.drawOne(roster).has_value());
    REQUIRE(engine.drawMultiple(roster, 3).empty());

    // 全部停用与空名单等价：没有候选人。
    Roster disabled;
    disabled.add("苏婉宁", false);
    disabled.add("林砚舟", false);
    REQUIRE_FALSE(engine.drawOne(disabled).has_value());
    REQUIRE(engine.drawMultiple(disabled, 2).empty());
}

TEST_CASE("Single candidate is always drawn", "[draw]") {
    DrawEngine engine = makeEngine();
    Roster roster;
    roster.add("苏婉宁");
    roster.add("林砚舟", false);

    for (int attempt = 0; attempt < 20; ++attempt) {
        const auto winner = engine.drawOne(roster);
        REQUIRE(winner.has_value());
        REQUIRE(*winner == "苏婉宁");
    }
}

TEST_CASE("Winner always comes from candidates", "[draw]") {
    DrawEngine engine = makeEngine();
    Roster roster;
    roster.add("苏婉宁");
    roster.add("林砚舟");
    roster.add("顾南乔");
    roster.add("白清让");
    roster.add("沈亦初", false);

    for (int attempt = 0; attempt < 50; ++attempt) {
        const auto winner = engine.drawOne(roster);
        REQUIRE(winner.has_value());
        REQUIRE(*winner != "沈亦初");
    }
}

TEST_CASE("Multiple draws are unique and bounded by pool size", "[draw]") {
    DrawEngine engine = makeEngine();
    Roster roster;
    roster.add("苏婉宁");
    roster.add("林砚舟");
    roster.add("顾南乔");

    const auto pair = engine.drawMultiple(roster, 2);
    REQUIRE(pair.size() == 2);
    REQUIRE(pair[0] != pair[1]);

    const auto all = engine.drawMultiple(roster, 10);
    REQUIRE(all.size() == 3);

    std::vector<std::string> sorted = all;
    std::sort(sorted.begin(), sorted.end());
    REQUIRE(std::unique(sorted.begin(), sorted.end()) == sorted.end());

    // size_t 请求数超过 int 上限时先夹到 int 上限，再按池容量截断，不会窄化成负数。
    const auto huge = engine.drawMultiple(roster, std::numeric_limits<std::size_t>::max());
    REQUIRE(huge.size() == 3);
    REQUIRE(nameSet(engine.draw(roster.enabledParticipants(), 3, DrawStrategyKind::Random).winners).size() == 3);
}

TEST_CASE("Zero count yields empty result", "[draw]") {
    DrawEngine engine = makeEngine();
    Roster roster;
    roster.add("苏婉宁");

    REQUIRE(engine.drawMultiple(roster, 0).empty());
}

TEST_CASE("draw returns an empty outcome for non-positive counts and empty pools", "[draw][edge]") {
    const std::vector<Participant> pool = makePool(5);
    const std::vector<DrawStrategyKind> strategies = {DrawStrategyKind::Random, DrawStrategyKind::NoRepeat,
                                                      DrawStrategyKind::Weighted};

    for (const DrawStrategyKind strategy : strategies) {
        DrawEngine engine = makeEngine();

        for (const DrawOutcome &outcome :
             {engine.draw({}, 3, strategy), engine.draw(pool, 0, strategy), engine.draw(pool, -4, strategy)}) {
            REQUIRE(outcome.winners.empty());
            REQUIRE(outcome.indices.empty());
            REQUIRE(outcome.picks.empty());
            REQUIRE(outcome.strategy == strategy);
            REQUIRE(outcome.strategyName == expectedStrategyName(strategy));
        }
    }

    DrawEngine engine = makeEngine();
    const DrawOutcome unknown = engine.draw(pool, 0, static_cast<DrawStrategyKind>(7));
    REQUIRE(unknown.winners.empty());
    REQUIRE(unknown.strategy == DrawStrategyKind::Random);
    REQUIRE(unknown.strategyName == "random");
}

TEST_CASE("draw truncates oversized counts and returns the whole pool", "[draw]") {
    const std::vector<Participant> pool = makePool(5);
    const std::set<std::string> poolNames = nameSet(pool);
    const std::vector<DrawStrategyKind> strategies = {DrawStrategyKind::Random, DrawStrategyKind::NoRepeat,
                                                      DrawStrategyKind::Weighted};

    for (const DrawStrategyKind strategy : strategies) {
        DrawEngine engine = makeEngine();
        const DrawOutcome outcome = engine.draw(pool, 10, strategy);

        REQUIRE(outcome.winners.size() == pool.size());
        REQUIRE(allNamesUnique(outcome.winners));
        REQUIRE(nameSet(outcome.winners) == poolNames);
        REQUIRE(outcome.indices.size() == pool.size());
        REQUIRE(outcome.picks.size() == pool.size());
        requireConsistentOutcome(outcome, pool);

        std::vector<std::size_t> sortedIndices = outcome.indices;
        std::sort(sortedIndices.begin(), sortedIndices.end());
        REQUIRE(sortedIndices == std::vector<std::size_t>{0, 1, 2, 3, 4});
    }
}

TEST_CASE("Weighted draw still returns every participant when all weights are zero", "[draw][weighted]") {
    std::vector<Participant> pool = makePool(4);
    for (Participant &participant : pool) {
        participant.weight = 0;
    }

    DrawEngine engine = makeEngine();
    const DrawOutcome outcome = engine.draw(pool, 4, DrawStrategyKind::Weighted);
    REQUIRE(outcome.winners.size() == 4);
    REQUIRE(allNamesUnique(outcome.winners));
    REQUIRE(nameSet(outcome.winners) == nameSet(pool));
    for (const auto &pick : outcome.picks) {
        REQUIRE(pick.fallback);
    }
}

TEST_CASE("draw reports strategy metadata and consistent audit picks", "[draw]") {
    const std::vector<Participant> pool = makePool(6);
    const std::vector<DrawStrategyKind> strategies = {DrawStrategyKind::Random, DrawStrategyKind::NoRepeat,
                                                      DrawStrategyKind::Weighted};

    for (const DrawStrategyKind strategy : strategies) {
        DrawEngine engine = makeEngine(31);
        const DrawOutcome outcome = engine.draw(pool, 3, strategy);

        REQUIRE(outcome.strategy == strategy);
        REQUIRE(outcome.strategyName == expectedStrategyName(strategy));
        requireConsistentOutcome(outcome, pool);

        for (const auto &pick : outcome.picks) {
            REQUIRE(pick.totalWeight > 0);
            REQUIRE(pick.pickedWeight > 0);
            if (strategy == DrawStrategyKind::Weighted) {
                if (pick.fallback) {
                    REQUIRE(pick.randomValue >= 0);
                    REQUIRE(pick.randomValue < pick.totalWeight);
                    REQUIRE(pick.pickedWeight == 1);
                } else {
                    REQUIRE(pick.randomValue >= 1);
                    REQUIRE(pick.randomValue <= pick.totalWeight);
                    REQUIRE(pick.pickedWeight <= xieqian::core::kMaxWeightMilli);
                }
            } else {
                REQUIRE(pick.randomValue >= 0);
                REQUIRE(pick.randomValue < pick.totalWeight);
                REQUIRE(pick.pickedWeight == 1);
                REQUIRE_FALSE(pick.fallback);
            }
        }
    }
}

TEST_CASE("Unknown strategy values fall back to Random", "[draw][edge]") {
    const std::vector<Participant> pool = makePool(6);

    for (const int raw : {3, 7, 99, -1, -42}) {
        DrawEngine unknownEngine = makeEngine(4242);
        DrawEngine randomEngine = makeEngine(4242);

        const DrawOutcome unknown = unknownEngine.draw(pool, 3, static_cast<DrawStrategyKind>(raw));
        const DrawOutcome random = randomEngine.draw(pool, 3, DrawStrategyKind::Random);

        REQUIRE(unknown.strategy == DrawStrategyKind::Random);
        REQUIRE(unknown.strategyName == "random");
        REQUIRE(unknown.indices == random.indices);
        REQUIRE(unknown.winners.size() == random.winners.size());
        for (std::size_t index = 0; index < unknown.winners.size(); ++index) {
            REQUIRE(unknown.winners[index].name == random.winners[index].name);
            REQUIRE(unknown.picks[index].randomValue == random.picks[index].randomValue);
            REQUIRE(unknown.picks[index].totalWeight == random.picks[index].totalWeight);
            REQUIRE(unknown.picks[index].pickedWeight == random.picks[index].pickedWeight);
            REQUIRE(unknown.picks[index].fallback == random.picks[index].fallback);
        }
        // 未知策略不应污染 NoRepeat 的已抽中历史。
        REQUIRE(unknownEngine.drawnHistory().empty());
    }
}

TEST_CASE("NoRepeat draws unique winners across consecutive calls", "[draw][strategy]") {
    DrawEngine engine = makeEngine();
    const std::vector<Participant> pool = makePool(10);

    const DrawOutcome first = engine.draw(pool, 5, DrawStrategyKind::NoRepeat);
    REQUIRE(first.winners.size() == 5);
    REQUIRE(allNamesUnique(first.winners));

    const DrawOutcome second = engine.draw(pool, 5, DrawStrategyKind::NoRepeat);
    REQUIRE(second.winners.size() == 5);
    REQUIRE(allNamesUnique(second.winners));

    const std::set<std::string> poolNames = nameSet(pool);
    const std::set<std::string> firstNames = nameSet(first.winners);
    for (const Participant &winner : second.winners) {
        REQUIRE(poolNames.contains(winner.name));
        REQUIRE_FALSE(firstNames.contains(winner.name));
    }

    REQUIRE(engine.drawnHistory().size() == 10);
    for (const Participant &participant : pool) {
        REQUIRE(engine.isDrawn(participant));
    }
}

TEST_CASE("NoRepeat falls back to drawn participants when pool exhausted", "[draw][strategy]") {
    DrawEngine engine = makeEngine();
    const std::vector<Participant> pool = makePool(5);

    const DrawOutcome first = engine.draw(pool, 5, DrawStrategyKind::NoRepeat);
    REQUIRE(first.winners.size() == 5);
    REQUIRE(allNamesUnique(first.winners));

    const DrawOutcome second = engine.draw(pool, 3, DrawStrategyKind::NoRepeat);
    REQUIRE(second.winners.size() == 3);
    REQUIRE(allNamesUnique(second.winners));

    const std::set<std::string> firstNames = nameSet(first.winners);
    for (const Participant &winner : second.winners) {
        REQUIRE(firstNames.contains(winner.name));
    }
    REQUIRE(engine.drawnHistory().size() == 5);
}

TEST_CASE("NoRepeat consumes unseen participants before repeating drawn ones", "[draw][strategy]") {
    DrawEngine engine = makeEngine();
    const std::vector<Participant> pool = makePool(6);

    // 预置 3 人已在历史中，剩余 3 人未抽中。
    engine.setDrawnHistory({xieqian::core::participantId(pool[1]), xieqian::core::participantId(pool[3]),
                            xieqian::core::participantId(pool[5])});

    const DrawOutcome first = engine.draw(pool, 3, DrawStrategyKind::NoRepeat);
    REQUIRE(first.winners.size() == 3);
    REQUIRE(nameSet(first.winners) == std::set<std::string>{pool[0].name, pool[2].name, pool[4].name});

    const DrawOutcome second = engine.draw(pool, 2, DrawStrategyKind::NoRepeat);
    REQUIRE(second.winners.size() == 2);
    REQUIRE(allNamesUnique(second.winners));
    for (const Participant &winner : second.winners) {
        REQUIRE(engine.isDrawn(winner));
    }
}

TEST_CASE("Random and Weighted draws leave NoRepeat history untouched", "[draw][strategy]") {
    DrawEngine engine = makeEngine();
    const std::vector<Participant> pool = makePool(5);

    REQUIRE(engine.draw(pool, 3, DrawStrategyKind::Random).winners.size() == 3);
    REQUIRE(engine.draw(pool, 2, DrawStrategyKind::Weighted).winners.size() == 2);
    REQUIRE(engine.drawnHistory().empty());

    const DrawOutcome exhaustive = engine.draw(pool, 5, DrawStrategyKind::NoRepeat);
    REQUIRE(exhaustive.winners.size() == 5);
    const std::vector<std::string> history = engine.drawnHistory();
    REQUIRE(history.size() == 5);

    REQUIRE(engine.draw(pool, 3, DrawStrategyKind::Random).winners.size() == 3);
    REQUIRE(engine.draw(pool, 2, DrawStrategyKind::Weighted).winners.size() == 2);
    REQUIRE(engine.drawnHistory() == history);
}

TEST_CASE("Random strategy ignores NoRepeat history", "[draw][strategy]") {
    DrawEngine engine = makeEngine();
    const std::vector<Participant> pool = makePool(5);

    const DrawOutcome exhaustive = engine.draw(pool, 5, DrawStrategyKind::NoRepeat);
    REQUIRE(exhaustive.winners.size() == 5);

    const DrawOutcome randomPair = engine.draw(pool, 3, DrawStrategyKind::Random);
    REQUIRE(randomPair.winners.size() == 3);
    REQUIRE(allNamesUnique(randomPair.winners));

    const DrawOutcome randomAfter = engine.draw(pool, 2, DrawStrategyKind::Random);
    REQUIRE(randomAfter.winners.size() == 2);
    REQUIRE(allNamesUnique(randomAfter.winners));

    // 全部 5 人已在 NoRepeat 历史里，但 Random 仍不写历史、不受其影响。
    REQUIRE(engine.drawnHistory().size() == 5);
}

TEST_CASE("drawOne and drawMultiple use Random and never touch NoRepeat history", "[draw][strategy]") {
    DrawEngine engine = makeEngine();
    Roster roster;
    roster.add("苏婉宁");
    roster.add("林砚舟");
    roster.add("顾南乔");

    const std::vector<Participant> pool = roster.enabledParticipants();
    const DrawOutcome exhaustive = engine.draw(pool, 3, DrawStrategyKind::NoRepeat);
    REQUIRE(exhaustive.winners.size() == 3);
    const std::vector<std::string> history = engine.drawnHistory();
    REQUIRE(history.size() == 3);

    const auto one = engine.drawOne(roster);
    REQUIRE(one.has_value());
    REQUIRE(nameSet(pool).contains(*one));
    const auto multiple = engine.drawMultiple(roster, 2);
    REQUIRE(multiple.size() == 2);
    REQUIRE(multiple[0] != multiple[1]);
    for (const std::string &name : multiple) {
        REQUIRE(nameSet(pool).contains(name));
    }

    // drawOne / drawMultiple 走等概率路径，不读也不写 NoRepeat 已抽中集合。
    REQUIRE(engine.drawnHistory() == history);
    for (const Participant &participant : pool) {
        REQUIRE(engine.isDrawn(participant));
    }
}

TEST_CASE("clearDrawnHistory makes previous winners eligible again", "[draw][strategy]") {
    DrawEngine engine = makeEngine();
    const std::vector<Participant> pool = makePool(3);

    int replays = 0;
    for (int round = 0; round < 30; ++round) {
        const DrawOutcome batch = engine.draw(pool, 2, DrawStrategyKind::NoRepeat);
        REQUIRE(batch.winners.size() == 2);
        REQUIRE(allNamesUnique(batch.winners));

        engine.clearDrawnHistory();
        REQUIRE(engine.drawnHistory().empty());

        const DrawOutcome repeated = engine.draw(pool, 2, DrawStrategyKind::NoRepeat);
        REQUIRE(repeated.winners.size() == 2);
        REQUIRE(allNamesUnique(repeated.winners));
        if (nameSet(repeated.winners) == nameSet(batch.winners)) {
            ++replays;
        }

        engine.clearDrawnHistory();
    }

    // 清空历史后两名已中签者重新进入未中签池，因此存在与上一批完全相同的结果。
    REQUIRE(replays > 0);

    const std::vector<Participant> pair = makePool(2);
    const DrawOutcome firstPair = engine.draw(pair, 2, DrawStrategyKind::NoRepeat);
    REQUIRE(firstPair.winners.size() == 2);
    REQUIRE(allNamesUnique(firstPair.winners));

    engine.clearDrawnHistory();

    const DrawOutcome secondPair = engine.draw(pair, 2, DrawStrategyKind::NoRepeat);
    REQUIRE(secondPair.winners.size() == 2);
    REQUIRE(allNamesUnique(secondPair.winners));
    REQUIRE(nameSet(secondPair.winners) == nameSet(firstPair.winners));
}

TEST_CASE("drawnHistory returns sorted unique ids and setDrawnHistory replaces history", "[draw][history]") {
    DrawEngine engine = makeEngine();

    engine.setDrawnHistory({"b", "a", "b", "c"});
    REQUIRE(engine.drawnHistory() == std::vector<std::string>{"a", "b", "c"});

    Participant probe;
    probe.studentId = "b";
    REQUIRE(engine.isDrawn(probe));

    probe.studentId = "z";
    REQUIRE_FALSE(engine.isDrawn(probe));

    engine.setDrawnHistory({});
    REQUIRE(engine.drawnHistory().empty());
    REQUIRE_FALSE(engine.isDrawn(probe));
}

TEST_CASE("setDrawnHistory restores a snapshot for transaction rollback", "[draw][history]") {
    DrawEngine engine = makeEngine();
    const std::vector<Participant> pool = makePool(5);

    const std::vector<std::string> emptySnapshot = engine.drawnHistory();
    const DrawOutcome firstBatch = engine.draw(pool, 2, DrawStrategyKind::NoRepeat);
    REQUIRE(firstBatch.winners.size() == 2);
    REQUIRE(engine.drawnHistory().size() == 2);

    // 模拟一次“抽奖成功但事务失败”：先快照，抽 1 人，再回滚到快照。
    const std::vector<std::string> snapshot = engine.drawnHistory();
    const DrawOutcome rolledBack = engine.draw(pool, 1, DrawStrategyKind::NoRepeat);
    REQUIRE(rolledBack.winners.size() == 1);
    REQUIRE(engine.drawnHistory().size() == 3);

    engine.setDrawnHistory(snapshot);
    REQUIRE(engine.drawnHistory() == snapshot);

    // 回滚后，被撤销的中签者重新可抽；已提交的 2 人仍不可抽。
    const DrawOutcome next = engine.draw(pool, 2, DrawStrategyKind::NoRepeat);
    REQUIRE(next.winners.size() == 2);
    REQUIRE(allNamesUnique(next.winners));
    const std::set<std::string> committed = nameSet(firstBatch.winners);
    for (const Participant &winner : next.winners) {
        REQUIRE_FALSE(committed.contains(winner.name));
    }

    // 回滚到空快照后，整池重新可抽且无重复。
    engine.setDrawnHistory(emptySnapshot);
    const DrawOutcome fresh = engine.draw(pool, 5, DrawStrategyKind::NoRepeat);
    REQUIRE(fresh.winners.size() == 5);
    REQUIRE(allNamesUnique(fresh.winners));
    REQUIRE(nameSet(fresh.winners) == nameSet(pool));
}

TEST_CASE("isDrawn matches participants by participantId with student id priority", "[draw][history]") {
    DrawEngine engine = makeEngine();
    const std::vector<Participant> pool = makePool(4);

    const DrawOutcome outcome = engine.draw(pool, 1, DrawStrategyKind::NoRepeat);
    REQUIRE(outcome.winners.size() == 1);
    const Participant winner = outcome.winners.front();
    REQUIRE(engine.isDrawn(winner));

    Participant renamed = winner;
    renamed.name = "改名的同一个人";
    REQUIRE(renamed.studentId == winner.studentId);
    REQUIRE(engine.isDrawn(renamed));

    Participant differentId = winner;
    differentId.studentId = "9999999";
    REQUIRE_FALSE(engine.isDrawn(differentId));

    // 无学号时按姓名匹配。
    Participant byName;
    byName.name = "离线同学";
    engine.setDrawnHistory({xieqian::core::participantId(byName)});
    REQUIRE(engine.isDrawn(byName));
    Participant sameName = byName;
    sameName.studentId = "8888888";
    REQUIRE_FALSE(engine.isDrawn(sameName));
}

TEST_CASE("Fixed random source makes draw sequences reproducible", "[draw][random]") {
    const std::vector<Participant> pool = makePool(8);

    for (const DrawStrategyKind strategy :
         {DrawStrategyKind::Random, DrawStrategyKind::NoRepeat, DrawStrategyKind::Weighted}) {
        DrawEngine first = makeEngine(424242);
        DrawEngine second = makeEngine(424242);

        for (int round = 0; round < 3; ++round) {
            const DrawOutcome a = first.draw(pool, 3, strategy);
            const DrawOutcome b = second.draw(pool, 3, strategy);
            REQUIRE(a.strategy == b.strategy);
            REQUIRE(a.strategyName == b.strategyName);
            REQUIRE(a.indices == b.indices);
            REQUIRE(a.winners.size() == b.winners.size());
            for (std::size_t index = 0; index < a.winners.size(); ++index) {
                REQUIRE(a.winners[index].name == b.winners[index].name);
                REQUIRE(a.picks[index].randomValue == b.picks[index].randomValue);
                REQUIRE(a.picks[index].totalWeight == b.picks[index].totalWeight);
                REQUIRE(a.picks[index].pickedWeight == b.picks[index].pickedWeight);
                REQUIRE(a.picks[index].fallback == b.picks[index].fallback);
            }
        }
        REQUIRE(first.drawnHistory() == second.drawnHistory());
    }
}

TEST_CASE("DrawEngine is movable without losing its random sequence", "[draw][edge]") {
    const std::vector<Participant> pool = makePool(6);
    DrawEngine reference = makeEngine(99);
    DrawEngine moved = makeEngine(99);

    DrawEngine relocated = std::move(moved);
    const DrawOutcome expected = reference.draw(pool, 3, DrawStrategyKind::Weighted);
    const DrawOutcome actual = relocated.draw(pool, 3, DrawStrategyKind::Weighted);

    REQUIRE(actual.indices == expected.indices);
    requireConsistentOutcome(actual, pool);
}

TEST_CASE("NoRepeat is driven by the injected random sequence", "[draw][random]") {
    // 池 3 人、抽 2 人：第 1 轮 bound=3 选中位置 2 → P2；第 2 轮 bound=2 选中位置 0 → P0。
    auto source = std::make_unique<SequenceSource>(
        std::vector<std::uint64_t>{rawValueForSample(3, 2), rawValueForSample(2, 0)});
    SequenceSource *rawSource = source.get();
    DrawEngine engine(std::move(source));
    const std::vector<Participant> pool = makePool(3);

    const DrawOutcome outcome = engine.draw(pool, 2, DrawStrategyKind::NoRepeat);

    REQUIRE(outcome.indices == std::vector<std::size_t>{2, 0});
    REQUIRE(outcome.picks.size() == 2);
    REQUIRE(outcome.picks[0].randomValue == 2);
    REQUIRE(outcome.picks[0].totalWeight == 3);
    REQUIRE(outcome.picks[0].pickedWeight == 1);
    REQUIRE_FALSE(outcome.picks[0].fallback);
    REQUIRE(outcome.picks[1].randomValue == 0);
    REQUIRE(outcome.picks[1].totalWeight == 2);
    REQUIRE(outcome.picks[1].pickedWeight == 1);
    REQUIRE_FALSE(outcome.picks[1].fallback);
    REQUIRE(rawSource->calls() == 2);
    REQUIRE(engine.drawnHistory() ==
            std::vector<std::string>{xieqian::core::participantId(pool[0]),
                                     xieqian::core::participantId(pool[2])});
}
