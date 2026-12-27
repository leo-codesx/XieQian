#include <catch2/catch_approx.hpp>
#include <catch2/catch_test_macros.hpp>

#include <algorithm>
#include <array>
#include <cmath>
#include <cstdint>
#include <set>
#include <stdexcept>
#include <string>
#include <utility>
#include <vector>

#include "xieqian/core/draw/genshin_gacha.h"

using Catch::Approx;
using xieqian::core::GenshinGachaConfig;
using xieqian::core::GenshinGachaStrategy;
using xieqian::core::GenshinItem;
using xieqian::core::GenshinPityState;
using xieqian::core::GenshinPullOutcome;
using xieqian::core::GenshinRarity;
using xieqian::core::RandomSource;

namespace {

// 契约 5.1：5★ 0.6% / 4★ 5.1% / 第 74 抽起 +6% / 第 90 抽硬保底 / 4★ 第 10 抽硬保底。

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

// 确定性 64 位随机源（SplitMix64）：同种子可复现，并记录消费次数。
class SplitMix64Source final : public RandomSource
{
   public:
    explicit SplitMix64Source(std::uint64_t seed) : state_(seed) {}

    std::uint64_t nextUInt64() override
    {
        ++calls_;
        state_ += 0x9E3779B97F4A7C15ULL;
        std::uint64_t z = state_;
        z = (z ^ (z >> 30)) * 0xBF58476D1CE4E5B9ULL;
        z = (z ^ (z >> 27)) * 0x94D049BB133111EBULL;
        return z ^ (z >> 31);
    }

    std::size_t calls() const
    {
        return calls_;
    }

   private:
    std::uint64_t state_;
    std::size_t calls_ = 0;
};

// 脚本化随机源：按给定序列逐个吐出；序列耗尽即抛异常（多消费一个随机数就会失败）。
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

// 恒返回最大值 999999 的随机源：用来构造最坏运气（每次都吃满保底）。
class MaxRollSource final : public RandomSource
{
   public:
    std::uint64_t nextUInt64() override
    {
        ++calls_;
        // 999999 >= 1'000'000 的拒绝阈值（551616），uniformBelow 恒返回 999999。
        return rawValueForSample(1'000'000ULL, 999'999ULL);
    }

    std::size_t calls() const
    {
        return calls_;
    }

   private:
    std::size_t calls_ = 0;
};

// 概率骰：bound = 1'000'000 的脚本值（0..999999）。
std::uint64_t roll(std::uint64_t sample)
{
    return rawValueForSample(1'000'000ULL, sample);
}

// 名称选择骰：bound = 目录大小 n，返回 sample 对应目录第 sample 项。
std::uint64_t nameRaw(std::uint64_t bound, std::uint64_t sample)
{
    return rawValueForSample(bound, sample);
}

const std::string &up5Name()
{
    return GenshinGachaStrategy::featuredFiveStarName();
}

const std::string &fiveName(std::size_t index)
{
    return GenshinGachaStrategy::standardFiveStarNames().at(index);
}

const std::string &fourName(std::size_t index)
{
    return GenshinGachaStrategy::fourStarNames().at(index);
}

const std::string &threeName(std::size_t index)
{
    return GenshinGachaStrategy::threeStarNames().at(index);
}

bool containsName(const std::vector<std::string> &catalog, const std::string &name)
{
    return std::find(catalog.begin(), catalog.end(), name) != catalog.end();
}

int nameIndex(const std::vector<std::string> &catalog, const std::string &name)
{
    for (std::size_t index = 0; index < catalog.size(); ++index) {
        if (catalog[index] == name) {
            return static_cast<int>(index);
        }
    }
    return -1;
}

void requireItem(const GenshinItem &item, const std::string &expectedName, GenshinRarity expectedRarity,
                 bool expectedFeatured, bool expectedRadiance)
{
    REQUIRE(item.name == expectedName);
    REQUIRE(item.rarity == expectedRarity);
    REQUIRE(item.isFeatured == expectedFeatured);
    REQUIRE(item.isCapturingRadiance == expectedRadiance);
}

void requireState(const GenshinPityState &state, int expectedPity5, int expectedPity4, bool expectedGuaranteedUP,
                  int expectedRadianceCounter, int expectedTotalPulls)
{
    REQUIRE(state.pity5 == expectedPity5);
    REQUIRE(state.pity4 == expectedPity4);
    REQUIRE(state.guaranteedUP == expectedGuaranteedUP);
    REQUIRE(state.radianceCounter == expectedRadianceCounter);
    REQUIRE(state.totalPulls == expectedTotalPulls);
}

}  // namespace

// ---------------------------------------------------------------------------
// 契约常量与名称目录
// ---------------------------------------------------------------------------

TEST_CASE("Genshin rarity values and probability constants match the contract", "[gacha][contract]") {
    static_assert(static_cast<int>(GenshinRarity::Three) == 3);
    static_assert(static_cast<int>(GenshinRarity::Four) == 4);
    static_assert(static_cast<int>(GenshinRarity::Five) == 5);
    static_assert(GenshinGachaStrategy::kBaseRate5Permille == 6);
    static_assert(GenshinGachaStrategy::kBaseRate4Permille == 51);
    static_assert(GenshinGachaStrategy::kSoftPityStart == 73);
    static_assert(GenshinGachaStrategy::kHardPity5 == 90);
    static_assert(GenshinGachaStrategy::kHardPity4 == 10);

    REQUIRE(static_cast<int>(GenshinRarity::Three) == 3);
    REQUIRE(static_cast<int>(GenshinRarity::Four) == 4);
    REQUIRE(static_cast<int>(GenshinRarity::Five) == 5);
    REQUIRE(GenshinGachaStrategy::kBaseRate5Permille == 6);
    REQUIRE(GenshinGachaStrategy::kBaseRate4Permille == 51);
    REQUIRE(GenshinGachaStrategy::kSoftPityStart == 73);
    REQUIRE(GenshinGachaStrategy::kHardPity5 == 90);
    REQUIRE(GenshinGachaStrategy::kHardPity4 == 10);
    REQUIRE(GenshinGachaStrategy::kSoftPityStep == Approx(0.06));

    // 默认保底状态：全部归零、大保底关闭、无明光计数。
    const GenshinPityState fresh;
    requireState(fresh, 0, 0, false, 0, 0);
    // 默认配置启用捕获明光。
    const GenshinGachaConfig defaultConfig;
    REQUIRE(defaultConfig.capturingRadianceEnabled);
}

TEST_CASE("Genshin name catalogs match the signed-off brand list and are unique", "[gacha][catalog]") {
    REQUIRE(GenshinGachaStrategy::featuredFiveStarName() == "鎏金·上上签");
    REQUIRE(GenshinGachaStrategy::standardFiveStarNames() ==
            std::vector<std::string>{"青玉·鸿运签", "朱砂·锦鲤签", "黛蓝·星河签"});
    REQUIRE(GenshinGachaStrategy::fourStarNames() ==
            std::vector<std::string>{"青玉·如意签", "鎏金·顺遂签", "朱砂·欢喜签", "黛蓝·澄心签", "青玉·相逢签"});
    REQUIRE(GenshinGachaStrategy::threeStarNames() ==
            std::vector<std::string>{"素笺·平安签", "素笺·清欢签", "素笺·从容签", "素笺·自在签", "素笺·如愿签",
                                     "素笺·知足签", "素笺·常乐签", "素笺·圆满签"});

    const std::vector<std::string> &standardFive = GenshinGachaStrategy::standardFiveStarNames();
    const std::vector<std::string> &fourStar = GenshinGachaStrategy::fourStarNames();
    const std::vector<std::string> &threeStar = GenshinGachaStrategy::threeStarNames();
    REQUIRE(standardFive.size() == 3);
    REQUIRE(fourStar.size() == 5);
    REQUIRE(threeStar.size() == 8);

    // 全部名称非空、互不重复（含 UP 与各目录之间）。
    std::set<std::string> all;
    all.insert(up5Name());
    all.insert(standardFive.begin(), standardFive.end());
    all.insert(fourStar.begin(), fourStar.end());
    all.insert(threeStar.begin(), threeStar.end());
    REQUIRE(all.size() == 1 + 3 + 5 + 8);
    for (const std::string &name : all) {
        REQUIRE_FALSE(name.empty());
    }
    // UP 名不在常驻 5★ 目录；5★ 目录与 4★ / 3★ 目录互不交叉。
    REQUIRE_FALSE(containsName(standardFive, up5Name()));
    for (const std::string &name : standardFive) {
        REQUIRE_FALSE(containsName(fourStar, name));
        REQUIRE_FALSE(containsName(threeStar, name));
    }
    for (const std::string &name : fourStar) {
        REQUIRE_FALSE(containsName(threeStar, name));
    }
}

// ---------------------------------------------------------------------------
// 概率函数与软 / 硬保底边界
// ---------------------------------------------------------------------------

TEST_CASE("rate5ForPity stays at 0.6% through pull 73 and rises 6 points from pull 74", "[gacha][rate]") {
    for (int candidate = 0; candidate <= 73; ++candidate) {
        REQUIRE(GenshinGachaStrategy::rate5ForPity(candidate) == Approx(0.006));
    }
    REQUIRE(GenshinGachaStrategy::rate5ForPity(74) == Approx(0.066));
    REQUIRE(GenshinGachaStrategy::rate5ForPity(75) == Approx(0.126));
    REQUIRE(GenshinGachaStrategy::rate5ForPity(76) == Approx(0.186));
    REQUIRE(GenshinGachaStrategy::rate5ForPity(89) == Approx(0.966));
    REQUIRE(GenshinGachaStrategy::rate5ForPity(90) == 1.0);
    REQUIRE(GenshinGachaStrategy::rate5ForPity(91) == 1.0);
    REQUIRE(GenshinGachaStrategy::rate5ForPity(180) == 1.0);

    // 第 74..89 抽线性递增，每抽恰好 +0.06，且始终 < 1。
    for (int candidate = 74; candidate <= 89; ++candidate) {
        REQUIRE(GenshinGachaStrategy::rate5ForPity(candidate) ==
                Approx(GenshinGachaStrategy::rate5ForPity(candidate - 1) + 0.06));
        REQUIRE(GenshinGachaStrategy::rate5ForPity(candidate) < 1.0);
        REQUIRE(GenshinGachaStrategy::rate5ForPity(candidate) > GenshinGachaStrategy::rate5ForPity(candidate - 1));
    }
}

TEST_CASE("rate4ForPity stays at 5.1% through pull 9 and hard-pities at pull 10", "[gacha][rate]") {
    for (int candidate = 0; candidate <= 9; ++candidate) {
        REQUIRE(GenshinGachaStrategy::rate4ForPity(candidate) == Approx(0.051));
    }
    REQUIRE(GenshinGachaStrategy::rate4ForPity(10) == 1.0);
    REQUIRE(GenshinGachaStrategy::rate4ForPity(11) == 1.0);
    REQUIRE(GenshinGachaStrategy::rate4ForPity(100) == 1.0);
}

TEST_CASE("Pull 73 keeps the base threshold and pull 74 starts soft pity", "[gacha][boundary]") {
    const GenshinGachaStrategy strategy;

    // candidatePity = 73（state.pity5 = 72）：阈值 6000，5999 命中、6000 未命中。
    {
        GenshinPityState state;
        state.pity5 = 72;
        SequenceSource source({roll(5'999), roll(0)});  // 5★ 命中 + 50/50 命中
        const GenshinItem item = strategy.pullOne(state, source);
        requireItem(item, up5Name(), GenshinRarity::Five, true, false);
        requireState(state, 0, 0, false, 0, 1);
        REQUIRE(source.calls() == 2);
    }
    {
        GenshinPityState state;
        state.pity5 = 72;
        // 5★ 未命中（6000 不小于阈值 6000）→ 4★ 未命中（51000 不小于 51000）→ 3★。
        SequenceSource source({roll(6'000), roll(51'000), nameRaw(8, 0)});
        const GenshinItem item = strategy.pullOne(state, source);
        requireItem(item, threeName(0), GenshinRarity::Three, false, false);
        requireState(state, 73, 1, false, 0, 1);
        REQUIRE(source.calls() == 3);
    }

    // candidatePity = 74（state.pity5 = 73）：阈值 66000。
    {
        GenshinPityState state;
        state.pity5 = 73;
        SequenceSource source({roll(65'999), roll(0)});
        const GenshinItem item = strategy.pullOne(state, source);
        requireItem(item, up5Name(), GenshinRarity::Five, true, false);
        requireState(state, 0, 0, false, 0, 1);
        REQUIRE(source.calls() == 2);
    }
    {
        GenshinPityState state;
        state.pity5 = 73;
        SequenceSource source({roll(66'000), roll(51'000), nameRaw(8, 0)});
        const GenshinItem item = strategy.pullOne(state, source);
        requireItem(item, threeName(0), GenshinRarity::Three, false, false);
        requireState(state, 74, 1, false, 0, 1);
        REQUIRE(source.calls() == 3);
    }

    // 第 1 抽基础阈值同样是 6000。
    {
        GenshinPityState state;
        SequenceSource source({roll(5'999), roll(0)});
        const GenshinItem item = strategy.pullOne(state, source);
        requireItem(item, up5Name(), GenshinRarity::Five, true, false);
        requireState(state, 0, 0, false, 0, 1);
    }
    {
        GenshinPityState state;
        SequenceSource source({roll(6'000), roll(51'000), nameRaw(8, 0)});
        const GenshinItem item = strategy.pullOne(state, source);
        requireItem(item, threeName(0), GenshinRarity::Three, false, false);
        requireState(state, 1, 1, false, 0, 1);
    }
}

TEST_CASE("Every soft-pity pull from 74 to 89 shifts the 5-star threshold by exactly 6%", "[gacha][boundary]") {
    const GenshinGachaStrategy strategy;

    for (int candidate = 74; candidate <= 89; ++candidate) {
        const std::uint64_t expectedThreshold =
            static_cast<std::uint64_t>(std::llround(GenshinGachaStrategy::rate5ForPity(candidate) * 1'000'000.0));
        // 74 → 66000，每抽 +60000，89 → 966000。
        REQUIRE(expectedThreshold == static_cast<std::uint64_t>(6'000 + (candidate - 73) * 60'000));

        // threshold - 1 命中 5★。
        {
            GenshinPityState state;
            state.pity5 = candidate - 1;
            SequenceSource source({roll(expectedThreshold - 1), roll(0)});
            const GenshinItem item = strategy.pullOne(state, source);
            requireItem(item, up5Name(), GenshinRarity::Five, true, false);
            requireState(state, 0, 0, false, 0, 1);
            REQUIRE(source.calls() == 2);
        }
        // threshold 恰好未命中 → 3★，5★ 候选保底推进到 candidate。
        {
            GenshinPityState state;
            state.pity5 = candidate - 1;
            SequenceSource source({roll(expectedThreshold), roll(51'000), nameRaw(8, static_cast<std::uint64_t>(candidate % 8))});
            const GenshinItem item = strategy.pullOne(state, source);
            requireItem(item, threeName(static_cast<std::size_t>(candidate % 8)), GenshinRarity::Three, false, false);
            requireState(state, candidate, 1, false, 0, 1);
            REQUIRE(source.calls() == 3);
        }
    }
}

TEST_CASE("The 90th pull is a guaranteed 5-star even on the worst roll", "[gacha][boundary]") {
    const GenshinGachaStrategy strategy;

    // state.pity5 = 89 → candidatePity = 90 → 阈值 1.0：r5 = 999999 仍命中。
    // 同时 4★ 也已垫到第 10 抽（pity4 = 9），但 5★ 优先并重置两个保底。
    {
        GenshinPityState state;
        state.pity5 = 89;
        state.pity4 = 9;
        state.totalPulls = 89;
        SequenceSource source({roll(999'999), roll(999'999), nameRaw(3, 1)});
        const GenshinItem item = strategy.pullOne(state, source);
        requireItem(item, fiveName(1), GenshinRarity::Five, false, false);
        requireState(state, 0, 0, true, 1, 90);
        REQUIRE(source.calls() == 3);
    }
    // r5 = 0、r50 = 0 → UP，不选名称。
    {
        GenshinPityState state;
        state.pity5 = 89;
        state.pity4 = 9;
        SequenceSource source({roll(0), roll(0)});
        const GenshinItem item = strategy.pullOne(state, source);
        requireItem(item, up5Name(), GenshinRarity::Five, true, false);
        requireState(state, 0, 0, false, 0, 1);
        REQUIRE(source.calls() == 2);
    }
    // 第 89 抽（阈值 966000）可以未命中 4★；第 90 抽接着必出 5★。
    {
        GenshinPityState state;
        state.pity5 = 88;
        state.pity4 = 9;
        SequenceSource source({roll(966'000), roll(999'999), nameRaw(5, 4)});
        const GenshinItem item = strategy.pullOne(state, source);
        requireItem(item, fourName(4), GenshinRarity::Four, false, false);
        requireState(state, 89, 0, false, 0, 1);
        REQUIRE(source.calls() == 3);
    }
    {
        GenshinPityState state;
        state.pity5 = 89;
        state.pity4 = 0;
        SequenceSource source({roll(999'999), roll(0)});
        const GenshinItem item = strategy.pullOne(state, source);
        requireItem(item, up5Name(), GenshinRarity::Five, true, false);
        requireState(state, 0, 0, false, 0, 1);
        REQUIRE(source.calls() == 2);
    }
}

TEST_CASE("A 4-star is guaranteed on the 10th pull since the last 4-star or 5-star", "[gacha][pity4]") {
    const GenshinGachaStrategy strategy;

    // 连续 9 抽 3★ 后，第 10 抽即使 r4 = 999999 也必出 4★。
    GenshinPityState state;
    std::vector<std::uint64_t> sequence;
    for (int index = 0; index < 9; ++index) {
        sequence.push_back(roll(999'999));  // 5★ 未命中
        sequence.push_back(roll(999'999));  // 4★ 未命中
        sequence.push_back(nameRaw(8, static_cast<std::uint64_t>(index % 8)));
    }
    sequence.push_back(roll(999'999));  // 第 10 抽 5★ 未命中
    sequence.push_back(roll(999'999));  // 第 10 抽 4★：候选保底 10 → 阈值 1.0 → 命中
    sequence.push_back(nameRaw(5, 4));
    SequenceSource source(std::move(sequence));

    for (int index = 0; index < 9; ++index) {
        const GenshinItem item = strategy.pullOne(state, source);
        requireItem(item, threeName(static_cast<std::size_t>(index % 8)), GenshinRarity::Three, false, false);
        requireState(state, index + 1, index + 1, false, 0, index + 1);
    }
    const GenshinItem tenth = strategy.pullOne(state, source);
    requireItem(tenth, fourName(4), GenshinRarity::Four, false, false);
    requireState(state, 10, 0, false, 0, 10);
    REQUIRE(source.calls() == 30);

    // 第 9 抽（候选保底 9）仍是基础 5.1%：50999 命中、51000 未命中。
    {
        GenshinPityState nearState;
        nearState.pity4 = 8;
        SequenceSource hitSource({roll(999'999), roll(50'999), nameRaw(5, 0)});
        const GenshinItem item = strategy.pullOne(nearState, hitSource);
        requireItem(item, fourName(0), GenshinRarity::Four, false, false);
        requireState(nearState, 1, 0, false, 0, 1);
        REQUIRE(hitSource.calls() == 3);
    }
    {
        GenshinPityState nearState;
        nearState.pity4 = 8;
        SequenceSource missSource({roll(999'999), roll(51'000), nameRaw(8, 0)});
        const GenshinItem item = strategy.pullOne(nearState, missSource);
        requireItem(item, threeName(0), GenshinRarity::Three, false, false);
        requireState(nearState, 1, 9, false, 0, 1);
        REQUIRE(missSource.calls() == 3);
    }
}

TEST_CASE("A 5-star takes precedence over a pending 4-star hard pity", "[gacha][pity4][precedence]") {
    const GenshinGachaStrategy strategy;

    // pity4 = 9 时下一抽本该必出 4★，但 5★ 先命中：不掷 4★ 骰，两个保底都清零。
    GenshinPityState state;
    state.pity4 = 9;
    SequenceSource source({roll(0), roll(0)});
    const GenshinItem item = strategy.pullOne(state, source);
    requireItem(item, up5Name(), GenshinRarity::Five, true, false);
    requireState(state, 0, 0, false, 0, 1);
    REQUIRE(source.calls() == 2);
}

// ---------------------------------------------------------------------------
// 随机消费顺序与 5★ / 4★ / 3★ 分支
// ---------------------------------------------------------------------------

TEST_CASE("3-star and 4-star pulls consume exactly 5-star, 4-star and name-index values", "[gacha][random-order]") {
    const GenshinGachaStrategy strategy;

    // 3★：3 个值（5★ 骰、4★ 骰、3★ 名称索引）。
    {
        GenshinPityState state;
        SequenceSource source({roll(999'999), roll(999'999), nameRaw(8, 5)});
        const GenshinItem item = strategy.pullOne(state, source);
        requireItem(item, threeName(5), GenshinRarity::Three, false, false);
        requireState(state, 1, 1, false, 0, 1);
        REQUIRE(source.calls() == 3);
    }
    // 4★：3 个值（5★ 骰、4★ 骰、4★ 名称索引）；只重置 4★ 保底，5★ 候选数保留。
    {
        GenshinPityState state;
        state.pity5 = 5;
        state.pity4 = 3;
        state.totalPulls = 8;
        SequenceSource source({roll(999'999), roll(0), nameRaw(5, 4)});
        const GenshinItem item = strategy.pullOne(state, source);
        requireItem(item, fourName(4), GenshinRarity::Four, false, false);
        requireState(state, 6, 0, false, 0, 9);
        REQUIRE(source.calls() == 3);
    }
    // 3★ / 4★ 不改动大保底与明光计数。
    {
        GenshinPityState state;
        state.guaranteedUP = true;
        state.radianceCounter = 2;
        SequenceSource source({roll(999'999), roll(0), nameRaw(5, 0)});
        const GenshinItem item = strategy.pullOne(state, source);
        requireItem(item, fourName(0), GenshinRarity::Four, false, false);
        requireState(state, 1, 0, true, 2, 1);
        REQUIRE(source.calls() == 3);
    }
    {
        GenshinPityState state;
        state.guaranteedUP = true;
        state.radianceCounter = 2;
        SequenceSource source({roll(999'999), roll(999'999), nameRaw(8, 1)});
        const GenshinItem item = strategy.pullOne(state, source);
        requireItem(item, threeName(1), GenshinRarity::Three, false, false);
        requireState(state, 1, 1, true, 2, 1);
        REQUIRE(source.calls() == 3);
    }
}

TEST_CASE("5-star branches consume random values in the contract order", "[gacha][random-order][five]") {
    const GenshinGachaStrategy strategy;

    // 50/50 命中：2 个值（5★ 骰 + 50/50），不选名称。
    {
        GenshinPityState state;
        SequenceSource source({roll(0), roll(499'999)});
        const GenshinItem item = strategy.pullOne(state, source);
        requireItem(item, up5Name(), GenshinRarity::Five, true, false);
        requireState(state, 0, 0, false, 0, 1);
        REQUIRE(source.calls() == 2);
    }
    // 50/50 歪：3 个值（5★ 骰 + 50/50 + 常驻 5★ 名称索引）。
    {
        GenshinPityState state;
        SequenceSource source({roll(0), roll(500'000), nameRaw(3, 2)});
        const GenshinItem item = strategy.pullOne(state, source);
        requireItem(item, fiveName(2), GenshinRarity::Five, false, false);
        requireState(state, 0, 0, true, 1, 1);
        REQUIRE(source.calls() == 3);
    }
    // counter = 1：不掷明光骰；歪 → c = min(3, 1+1) = 2，大保底置位。
    {
        GenshinPityState state;
        state.radianceCounter = 1;
        SequenceSource source({roll(0), roll(500'000), nameRaw(3, 0)});
        const GenshinItem item = strategy.pullOne(state, source);
        requireItem(item, fiveName(0), GenshinRarity::Five, false, false);
        requireState(state, 0, 0, true, 2, 1);
        REQUIRE(source.calls() == 3);
    }
    // counter = 1 时 50/50 命中：不掷明光骰，c = max(0, 1-1) = 0。
    {
        GenshinPityState state;
        state.radianceCounter = 1;
        SequenceSource source({roll(0), roll(499'999)});
        const GenshinItem item = strategy.pullOne(state, source);
        requireItem(item, up5Name(), GenshinRarity::Five, true, false);
        requireState(state, 0, 0, false, 0, 1);
        REQUIRE(source.calls() == 2);
    }
}

TEST_CASE("Guaranteed UP skips the 50/50, radiance roll and name selection", "[gacha][guarantee]") {
    const GenshinGachaStrategy strategy;

    // counter = 0：只消费 1 个 5★ 骰。
    {
        GenshinPityState state;
        state.guaranteedUP = true;
        SequenceSource source({roll(0)});
        const GenshinItem item = strategy.pullOne(state, source);
        requireItem(item, up5Name(), GenshinRarity::Five, true, false);
        requireState(state, 0, 0, false, 0, 1);
        REQUIRE(source.calls() == 1);
    }
    // counter = 3：大保底不是 50/50，不参与连歪计数，c 保持 3；不掷明光骰、不触发“必明光”。
    {
        GenshinPityState state;
        state.guaranteedUP = true;
        state.radianceCounter = 3;
        SequenceSource source({roll(0)});
        const GenshinItem item = strategy.pullOne(state, source);
        requireItem(item, up5Name(), GenshinRarity::Five, true, false);
        requireState(state, 0, 0, false, 3, 1);
        REQUIRE(source.calls() == 1);
    }
    // counter = 2：大保底后 c 保持 2（不改连歪计数），下一次非大保底 5★ 仍按 c = 2 判定 50% 明光。
    {
        GenshinPityState state;
        state.guaranteedUP = true;
        state.radianceCounter = 2;
        SequenceSource source({roll(0), roll(0), roll(499'999)});  // 大保底 + 下一次 5★ 明光触发
        const GenshinItem guaranteed = strategy.pullOne(state, source);
        requireItem(guaranteed, up5Name(), GenshinRarity::Five, true, false);
        requireState(state, 0, 0, false, 2, 1);
        const GenshinItem radiance = strategy.pullOne(state, source);
        requireItem(radiance, up5Name(), GenshinRarity::Five, true, true);
        requireState(state, 0, 0, false, 1, 2);
        REQUIRE(source.calls() == 3);
    }
    // 第 90 抽的大保底：r5 取最大值也命中，且不掷 50/50、不选名称。
    {
        GenshinPityState state;
        state.guaranteedUP = true;
        state.pity5 = 89;
        state.pity4 = 8;
        SequenceSource source({roll(999'999)});
        const GenshinItem item = strategy.pullOne(state, source);
        requireItem(item, up5Name(), GenshinRarity::Five, true, false);
        requireState(state, 0, 0, false, 0, 1);
        REQUIRE(source.calls() == 1);
    }
}

TEST_CASE("Capturing radiance rolls 50% at counter 2, never rolls at counter 3, and resets to 1", "[gacha][radiance]") {
    const GenshinGachaStrategy strategy;

    // c = 2：明光骰 499999 命中 → 2 个值（5★ 骰 + 明光骰），不掷 50/50、不选名称。
    {
        GenshinPityState state;
        state.radianceCounter = 2;
        SequenceSource source({roll(0), roll(499'999)});
        const GenshinItem item = strategy.pullOne(state, source);
        requireItem(item, up5Name(), GenshinRarity::Five, true, true);
        requireState(state, 0, 0, false, 1, 1);
        REQUIRE(source.calls() == 2);
    }
    // c = 2：明光骰 500000 未命中 → 继续掷 50/50；50/50 命中 → 普通 UP，c = 2-1 = 1。
    {
        GenshinPityState state;
        state.radianceCounter = 2;
        SequenceSource source({roll(0), roll(500'000), roll(0)});
        const GenshinItem item = strategy.pullOne(state, source);
        requireItem(item, up5Name(), GenshinRarity::Five, true, false);
        requireState(state, 0, 0, false, 1, 1);
        REQUIRE(source.calls() == 3);
    }
    // c = 2：明光骰未命中 + 50/50 歪 → c = min(3, 3) = 3，大保底置位，共 4 个值。
    {
        GenshinPityState state;
        state.radianceCounter = 2;
        SequenceSource source({roll(0), roll(500'000), roll(500'000), nameRaw(3, 1)});
        const GenshinItem item = strategy.pullOne(state, source);
        requireItem(item, fiveName(1), GenshinRarity::Five, false, false);
        requireState(state, 0, 0, true, 3, 1);
        REQUIRE(source.calls() == 4);
    }
    // c = 3：不掷明光骰、不掷 50/50、不选名称 → 只消费 1 个值就触发。
    {
        GenshinPityState state;
        state.radianceCounter = 3;
        SequenceSource source({roll(0)});
        const GenshinItem item = strategy.pullOne(state, source);
        requireItem(item, up5Name(), GenshinRarity::Five, true, true);
        requireState(state, 0, 0, false, 1, 1);
        REQUIRE(source.calls() == 1);
    }
    // 触发后计数为 1：下一次 5★ 从 c = 1 出发（不掷明光骰），歪后 c = 2。
    {
        GenshinPityState state;
        state.radianceCounter = 2;
        SequenceSource source({roll(0), roll(499'999),  // 第一次：明光触发
                              roll(0), roll(500'000), nameRaw(3, 2)});  // 第二次：普通 50/50 歪
        const GenshinItem first = strategy.pullOne(state, source);
        requireItem(first, up5Name(), GenshinRarity::Five, true, true);
        requireState(state, 0, 0, false, 1, 1);
        const GenshinItem second = strategy.pullOne(state, source);
        requireItem(second, fiveName(2), GenshinRarity::Five, false, false);
        requireState(state, 0, 0, true, 2, 2);
        REQUIRE(source.calls() == 5);
    }
    // c = 0：不掷明光骰（仅 5★ 骰 + 50/50 两个值）。
    {
        GenshinPityState state;
        SequenceSource source({roll(0), roll(499'999)});
        const GenshinItem item = strategy.pullOne(state, source);
        requireItem(item, up5Name(), GenshinRarity::Five, true, false);
        requireState(state, 0, 0, false, 0, 1);
        REQUIRE(source.calls() == 2);
    }
}

TEST_CASE("Capturing radiance is reachable through losses and guarantees from a fresh state",
          "[gacha][radiance][reachability]") {
    const GenshinGachaStrategy strategy;

    // 从 fresh 出发的完整可达序列：
    //   歪(c=1,g) → 大保底(c=1) → 歪(c=2,g) → 大保底(c=2) → 50/50 明光触发(c=1)
    //   → 歪(c=2,g) → 大保底(c=2) → 明光骰失败+50/50 歪(c=3,g) → 大保底(c=3) → 必明光(c=1)。
    // 证明：大保底不改变连歪计数，连歪 2 次后 50% 明光、连歪 3 次后必明光，触发后 c=1。
    GenshinPityState state;
    SequenceSource source({
        roll(0), roll(500'000), nameRaw(3, 0),              // 1. 歪：c = 1, g = true
        roll(0),                                            // 2. 大保底：c 保持 1
        roll(0), roll(500'000), nameRaw(3, 1),              // 3. 再歪：c = 2, g = true
        roll(0),                                            // 4. 大保底：c 保持 2
        roll(0), roll(499'999),                             // 5. c = 2 明光骰命中
        roll(0), roll(500'000), nameRaw(3, 2),              // 6. 再歪：c = 2, g = true
        roll(0),                                            // 7. 大保底：c 保持 2
        roll(0), roll(500'000), roll(500'000), nameRaw(3, 0),  // 8. 明光骰失败 + 歪：c = 3, g = true
        roll(0),                                            // 9. 大保底：c 保持 3
        roll(0),                                            // 10. c = 3 必明光（不掷明光骰/50/50）
    });

    // 1. 歪：非 UP，进入大保底，连歪计数 1。
    const GenshinItem first = strategy.pullOne(state, source);
    requireItem(first, fiveName(0), GenshinRarity::Five, false, false);
    requireState(state, 0, 0, true, 1, 1);

    // 2. 大保底：UP 且非明光，不改变连歪计数（仍为 1）。
    const GenshinItem second = strategy.pullOne(state, source);
    requireItem(second, up5Name(), GenshinRarity::Five, true, false);
    requireState(state, 0, 0, false, 1, 2);

    // 3. 再歪：c = 2，进入大保底。
    const GenshinItem third = strategy.pullOne(state, source);
    requireItem(third, fiveName(1), GenshinRarity::Five, false, false);
    requireState(state, 0, 0, true, 2, 3);

    // 4. 大保底：UP 且非明光，c 保持 2。
    const GenshinItem fourth = strategy.pullOne(state, source);
    requireItem(fourth, up5Name(), GenshinRarity::Five, true, false);
    requireState(state, 0, 0, false, 2, 4);

    // 5. 连歪 2 次后的 50/50：明光骰命中 → 明光 UP，计数回到 1。
    const GenshinItem fifth = strategy.pullOne(state, source);
    requireItem(fifth, up5Name(), GenshinRarity::Five, true, true);
    requireState(state, 0, 0, false, 1, 5);

    // 6. 明光后计数为 1：再歪只到 c = 2。
    const GenshinItem sixth = strategy.pullOne(state, source);
    requireItem(sixth, fiveName(2), GenshinRarity::Five, false, false);
    requireState(state, 0, 0, true, 2, 6);

    // 7. 大保底：UP 且非明光，c 保持 2。
    const GenshinItem seventh = strategy.pullOne(state, source);
    requireItem(seventh, up5Name(), GenshinRarity::Five, true, false);
    requireState(state, 0, 0, false, 2, 7);

    // 8. c = 2 时明光骰失败，继续 50/50 又歪 → c = 3，进入大保底。
    const GenshinItem eighth = strategy.pullOne(state, source);
    requireItem(eighth, fiveName(0), GenshinRarity::Five, false, false);
    requireState(state, 0, 0, true, 3, 8);

    // 9. 大保底：UP 且非明光，c 保持 3（不触发必明光）。
    const GenshinItem ninth = strategy.pullOne(state, source);
    requireItem(ninth, up5Name(), GenshinRarity::Five, true, false);
    requireState(state, 0, 0, false, 3, 9);

    // 10. 连歪 3 次（c = 3）后的下一个非大保底 5★：不掷明光骰/50/50 直接明光。
    const GenshinItem tenth = strategy.pullOne(state, source);
    requireItem(tenth, up5Name(), GenshinRarity::Five, true, true);
    requireState(state, 0, 0, false, 1, 10);

    REQUIRE(source.calls() == 20);
}

TEST_CASE("Disabling capturing radiance skips the radiance roll but still maintains the loss counter",
          "[gacha][radiance][config]") {
    const GenshinGachaStrategy strategy;
    GenshinGachaConfig disabled;
    disabled.capturingRadianceEnabled = false;

    // c = 2 且歪：不掷明光骰（3 个值），计数 c = min(3, 2+1) = 3、大保底置位。
    {
        GenshinPityState state;
        state.radianceCounter = 2;
        SequenceSource source({roll(0), roll(500'000), nameRaw(3, 0)});
        const GenshinItem item = strategy.pullOne(state, source, disabled);
        requireItem(item, fiveName(0), GenshinRarity::Five, false, false);
        requireState(state, 0, 0, true, 3, 1);
        REQUIRE(source.calls() == 3);
    }
    // c = 3 且 50/50 命中：不会强制明光，普通 UP，计数 c = max(0, 3-1) = 2（2 个值）。
    {
        GenshinPityState state;
        state.radianceCounter = 3;
        SequenceSource source({roll(0), roll(499'999)});
        const GenshinItem item = strategy.pullOne(state, source, disabled);
        requireItem(item, up5Name(), GenshinRarity::Five, true, false);
        requireState(state, 0, 0, false, 2, 1);
        REQUIRE(source.calls() == 2);
    }
    // c = 2 且 50/50 命中：普通 UP，计数 c = max(0, 2-1) = 1。
    {
        GenshinPityState state;
        state.radianceCounter = 2;
        SequenceSource source({roll(0), roll(499'999)});
        const GenshinItem item = strategy.pullOne(state, source, disabled);
        requireItem(item, up5Name(), GenshinRarity::Five, true, false);
        requireState(state, 0, 0, false, 1, 1);
        REQUIRE(source.calls() == 2);
    }
    // 关闭明光时大保底仍然生效；大保底不改连歪计数（c 保持 2）。
    {
        GenshinPityState state;
        state.guaranteedUP = true;
        state.radianceCounter = 2;
        SequenceSource source({roll(0)});
        const GenshinItem item = strategy.pullOne(state, source, disabled);
        requireItem(item, up5Name(), GenshinRarity::Five, true, false);
        requireState(state, 0, 0, false, 2, 1);
        REQUIRE(source.calls() == 1);
    }
    // 大保底用掉后，下一次 5★ 恢复普通 50/50；关闭明光时歪了仍照常累计 c = 3。
    {
        GenshinPityState state;
        state.guaranteedUP = true;
        state.radianceCounter = 2;
        SequenceSource source({roll(0), roll(0), roll(500'000), nameRaw(3, 0)});
        const GenshinItem first = strategy.pullOne(state, source, disabled);
        requireItem(first, up5Name(), GenshinRarity::Five, true, false);
        requireState(state, 0, 0, false, 2, 1);
        const GenshinItem second = strategy.pullOne(state, source, disabled);
        requireItem(second, fiveName(0), GenshinRarity::Five, false, false);
        requireState(state, 0, 0, true, 3, 2);
        REQUIRE(source.calls() == 4);
    }
}

// ---------------------------------------------------------------------------
// 十连（pullMany）
// ---------------------------------------------------------------------------

TEST_CASE("pullMany preserves pull order and aggregates the ten-pull summary", "[gacha][ten]") {
    const GenshinGachaStrategy strategy;
    GenshinPityState state;

    std::vector<std::uint64_t> sequence;
    // 第 1 抽：4★ 目录第 0 项。
    sequence.push_back(roll(999'999));
    sequence.push_back(roll(0));
    sequence.push_back(nameRaw(5, 0));
    // 第 2..4 抽：3★ 目录第 1..3 项。
    for (int index = 1; index <= 3; ++index) {
        sequence.push_back(roll(999'999));
        sequence.push_back(roll(999'999));
        sequence.push_back(nameRaw(8, static_cast<std::uint64_t>(index)));
    }
    // 第 5 抽：5★ 歪（50/50 = 500000）→ 常驻 5★ 目录第 1 项。
    sequence.push_back(roll(0));
    sequence.push_back(roll(500'000));
    sequence.push_back(nameRaw(3, 1));
    // 第 6..9 抽：3★ 目录第 4..7 项。
    for (int index = 4; index <= 7; ++index) {
        sequence.push_back(roll(999'999));
        sequence.push_back(roll(999'999));
        sequence.push_back(nameRaw(8, static_cast<std::uint64_t>(index)));
    }
    // 第 10 抽：大保底 5★ UP，只消费 1 个 5★ 骰。
    sequence.push_back(roll(0));

    SequenceSource source(std::move(sequence));
    const GenshinPullOutcome outcome = strategy.pullMany(state, 10, source);

    REQUIRE(outcome.items.size() == 10);
    requireItem(outcome.items[0], fourName(0), GenshinRarity::Four, false, false);
    requireItem(outcome.items[1], threeName(1), GenshinRarity::Three, false, false);
    requireItem(outcome.items[2], threeName(2), GenshinRarity::Three, false, false);
    requireItem(outcome.items[3], threeName(3), GenshinRarity::Three, false, false);
    requireItem(outcome.items[4], fiveName(1), GenshinRarity::Five, false, false);
    requireItem(outcome.items[5], threeName(4), GenshinRarity::Three, false, false);
    requireItem(outcome.items[6], threeName(5), GenshinRarity::Three, false, false);
    requireItem(outcome.items[7], threeName(6), GenshinRarity::Three, false, false);
    requireItem(outcome.items[8], threeName(7), GenshinRarity::Three, false, false);
    requireItem(outcome.items[9], up5Name(), GenshinRarity::Five, true, false);

    REQUIRE(outcome.maxRarity == 5);
    REQUIRE(outcome.hasFeatured);
    REQUIRE_FALSE(outcome.hasCapturingRadiance);
    // 第 5 抽歪 → c = 1；第 10 抽大保底不改连歪计数 → 抽后 c 仍为 1。
    requireState(outcome.state, 0, 0, false, 1, 10);
    requireState(state, 0, 0, false, 1, 10);
    REQUIRE(source.calls() == 28);
}

TEST_CASE("pullMany guarantees the 4-star on the 10th pull when the first nine are 3-stars", "[gacha][ten][pity4]") {
    const GenshinGachaStrategy strategy;
    GenshinPityState state;

    std::vector<std::uint64_t> sequence;
    for (int index = 0; index < 9; ++index) {
        sequence.push_back(roll(999'999));
        sequence.push_back(roll(999'999));
        sequence.push_back(nameRaw(8, static_cast<std::uint64_t>(index % 8)));
    }
    sequence.push_back(roll(999'999));  // 第 10 抽 5★ 未命中
    sequence.push_back(roll(999'999));  // 第 10 抽 4★ 保底命中（999999 < 1'000'000）
    sequence.push_back(nameRaw(5, 4));

    SequenceSource source(std::move(sequence));
    const GenshinPullOutcome outcome = strategy.pullMany(state, 10, source);

    REQUIRE(outcome.items.size() == 10);
    for (int index = 0; index < 9; ++index) {
        requireItem(outcome.items[static_cast<std::size_t>(index)],
                    threeName(static_cast<std::size_t>(index % 8)), GenshinRarity::Three, false, false);
    }
    requireItem(outcome.items[9], fourName(4), GenshinRarity::Four, false, false);
    REQUIRE(outcome.maxRarity == 4);
    REQUIRE_FALSE(outcome.hasFeatured);
    REQUIRE_FALSE(outcome.hasCapturingRadiance);
    requireState(outcome.state, 10, 0, false, 0, 10);
    requireState(state, 10, 0, false, 0, 10);
    REQUIRE(source.calls() == 30);
}

TEST_CASE("pullMany aggregates capturing radiance and the featured flag", "[gacha][ten][radiance]") {
    const GenshinGachaStrategy strategy;
    GenshinPityState state;
    state.pity5 = 89;
    state.radianceCounter = 2;

    std::vector<std::uint64_t> sequence;
    // 第 1 抽：第 90 抽硬保底 5★ 命中；c = 2 明光骰 499999 触发。
    sequence.push_back(roll(999'999));
    sequence.push_back(roll(499'999));
    // 第 2..10 抽：9 个 3★（3★ 目录 0..7、0）。
    for (int index = 0; index < 9; ++index) {
        sequence.push_back(roll(999'999));
        sequence.push_back(roll(999'999));
        sequence.push_back(nameRaw(8, static_cast<std::uint64_t>(index % 8)));
    }

    SequenceSource source(std::move(sequence));
    const GenshinPullOutcome outcome = strategy.pullMany(state, 10, source);

    REQUIRE(outcome.items.size() == 10);
    requireItem(outcome.items[0], up5Name(), GenshinRarity::Five, true, true);
    for (int index = 1; index < 10; ++index) {
        requireItem(outcome.items[static_cast<std::size_t>(index)],
                    threeName(static_cast<std::size_t>((index - 1) % 8)), GenshinRarity::Three, false, false);
    }
    REQUIRE(outcome.maxRarity == 5);
    REQUIRE(outcome.hasFeatured);
    REQUIRE(outcome.hasCapturingRadiance);
    // 明光触发后 c = 1；其后 9 个 3★ 把两个保底各推到 9。
    requireState(outcome.state, 9, 9, false, 1, 10);
    requireState(state, 9, 9, false, 1, 10);
    REQUIRE(source.calls() == 29);
}

TEST_CASE("pullMany clamps the requested count into 1..10", "[gacha][ten][edge]") {
    const GenshinGachaStrategy strategy;

    const auto checkCount = [&strategy](int requested, std::size_t expectedItems) {
        GenshinPityState state;
        SplitMix64Source source(0xC0FFEEULL + static_cast<std::uint64_t>(requested + 16));
        const GenshinPullOutcome outcome = strategy.pullMany(state, requested, source);
        REQUIRE(outcome.items.size() == expectedItems);
        REQUIRE(state.totalPulls == static_cast<int>(expectedItems));
        requireState(outcome.state, state.pity5, state.pity4, state.guaranteedUP, state.radianceCounter,
                     static_cast<int>(expectedItems));

        int maxRarity = 3;
        bool hasFeatured = false;
        bool hasRadiance = false;
        for (const GenshinItem &item : outcome.items) {
            maxRarity = std::max(maxRarity, static_cast<int>(item.rarity));
            hasFeatured = hasFeatured || item.isFeatured;
            hasRadiance = hasRadiance || item.isCapturingRadiance;
            REQUIRE_FALSE(item.name.empty());
        }
        REQUIRE(outcome.maxRarity == maxRarity);
        REQUIRE(outcome.hasFeatured == hasFeatured);
        REQUIRE(outcome.hasCapturingRadiance == hasRadiance);
    };

    checkCount(-5, 1);
    checkCount(0, 1);
    checkCount(1, 1);
    checkCount(10, 10);
    checkCount(11, 10);
    checkCount(100, 10);
}

TEST_CASE("pullMany matches ten sequential pullOne calls over 2,000 pulls", "[gacha][ten][determinism]") {
    const GenshinGachaStrategy strategy;
    GenshinPityState viaMany;
    GenshinPityState viaOne;
    SplitMix64Source manySource(0x1300ULL);
    SplitMix64Source oneSource(0x1300ULL);

    for (int batch = 0; batch < 200; ++batch) {
        const GenshinPullOutcome outcome = strategy.pullMany(viaMany, 10, manySource);
        REQUIRE(outcome.items.size() == 10);

        int maxRarity = 3;
        bool hasFeatured = false;
        bool hasRadiance = false;
        for (std::size_t index = 0; index < outcome.items.size(); ++index) {
            const GenshinItem expected = strategy.pullOne(viaOne, oneSource);
            const GenshinItem &actual = outcome.items[index];
            REQUIRE(actual.name == expected.name);
            REQUIRE(actual.rarity == expected.rarity);
            REQUIRE(actual.isFeatured == expected.isFeatured);
            REQUIRE(actual.isCapturingRadiance == expected.isCapturingRadiance);

            maxRarity = std::max(maxRarity, static_cast<int>(actual.rarity));
            hasFeatured = hasFeatured || actual.isFeatured;
            hasRadiance = hasRadiance || actual.isCapturingRadiance;
        }
        REQUIRE(outcome.maxRarity == maxRarity);
        REQUIRE(outcome.hasFeatured == hasFeatured);
        REQUIRE(outcome.hasCapturingRadiance == hasRadiance);
        requireState(outcome.state, viaOne.pity5, viaOne.pity4, viaOne.guaranteedUP, viaOne.radianceCounter,
                     viaOne.totalPulls);
        requireState(viaMany, viaOne.pity5, viaOne.pity4, viaOne.guaranteedUP, viaOne.radianceCounter,
                     viaOne.totalPulls);
    }

    REQUIRE(viaMany.totalPulls == 2000);
    REQUIRE(viaOne.totalPulls == 2000);
    REQUIRE(manySource.calls() == oneSource.calls());
}

TEST_CASE("demoForceRadiance forces a radiance 5-star without consuming random values", "[gacha][demo]") {
    const GenshinGachaStrategy strategy;

    // pullOne：即使处于大保底 / 高连歪计数 / 已垫保底，演示强制也直接产出明光 UP 5★；
    // 不消耗随机数（空序列若被消费会抛异常），抽后保底清零、大保底解除、c = 1。
    {
        GenshinPityState state;
        state.pity5 = 42;
        state.pity4 = 7;
        state.guaranteedUP = true;
        state.radianceCounter = 3;
        state.totalPulls = 100;
        GenshinGachaConfig config;
        config.demoForceRadiance = true;
        SequenceSource source({});
        const GenshinItem item = strategy.pullOne(state, source, config);
        requireItem(item, up5Name(), GenshinRarity::Five, true, true);
        requireState(state, 0, 0, false, 1, 101);
        REQUIRE(source.calls() == 0);
    }
    // 演示是显式强制：即使关闭捕获明光开关也生效。
    {
        GenshinPityState state;
        GenshinGachaConfig config;
        config.demoForceRadiance = true;
        config.capturingRadianceEnabled = false;
        SequenceSource source({});
        const GenshinItem item = strategy.pullOne(state, source, config);
        requireItem(item, up5Name(), GenshinRarity::Five, true, true);
        requireState(state, 0, 0, false, 1, 1);
        REQUIRE(source.calls() == 0);
    }
    // pullMany：仅第一抽应用 demo，其余 9 抽正常消费随机数（从 c = 1、无保底开始）。
    {
        GenshinPityState state;
        state.pity5 = 30;
        state.pity4 = 6;
        state.guaranteedUP = true;
        state.radianceCounter = 2;
        GenshinGachaConfig config;
        config.demoForceRadiance = true;
        std::vector<std::uint64_t> sequence;
        for (int index = 0; index < 9; ++index) {
            sequence.push_back(roll(999'999));
            sequence.push_back(roll(999'999));
            sequence.push_back(nameRaw(8, static_cast<std::uint64_t>(index % 8)));
        }
        SequenceSource source(std::move(sequence));
        const GenshinPullOutcome outcome = strategy.pullMany(state, 10, source, config);
        REQUIRE(outcome.items.size() == 10);
        requireItem(outcome.items[0], up5Name(), GenshinRarity::Five, true, true);
        for (int index = 1; index < 10; ++index) {
            requireItem(outcome.items[static_cast<std::size_t>(index)],
                        threeName(static_cast<std::size_t>((index - 1) % 8)), GenshinRarity::Three, false, false);
        }
        REQUIRE(outcome.maxRarity == 5);
        REQUIRE(outcome.hasFeatured);
        REQUIRE(outcome.hasCapturingRadiance);
        requireState(outcome.state, 9, 9, false, 1, 10);
        requireState(state, 9, 9, false, 1, 10);
        REQUIRE(source.calls() == 27);
    }
    // pullMany(count = 0 → 夹到 1) 只出演示那一抽，仍不消费随机数。
    {
        GenshinPityState state;
        GenshinGachaConfig config;
        config.demoForceRadiance = true;
        SequenceSource source({});
        const GenshinPullOutcome outcome = strategy.pullMany(state, 0, source, config);
        REQUIRE(outcome.items.size() == 1);
        requireItem(outcome.items[0], up5Name(), GenshinRarity::Five, true, true);
        REQUIRE(outcome.maxRarity == 5);
        REQUIRE(outcome.hasFeatured);
        REQUIRE(outcome.hasCapturingRadiance);
        requireState(outcome.state, 0, 0, false, 1, 1);
        REQUIRE(source.calls() == 0);
    }
    // 未启用 demo 时第一抽恢复普通流程。
    {
        GenshinPityState state;
        SequenceSource source({roll(999'999), roll(999'999), nameRaw(8, 0)});
        const GenshinItem item = strategy.pullOne(state, source);
        requireItem(item, threeName(0), GenshinRarity::Three, false, false);
        requireState(state, 1, 1, false, 0, 1);
        REQUIRE(source.calls() == 3);
    }
}

// ---------------------------------------------------------------------------
// 确定性
// ---------------------------------------------------------------------------

namespace {

struct GachaTrace {
    std::vector<std::string> items;
    std::vector<std::string> states;
    std::size_t calls = 0;
};

GachaTrace runTrace(std::uint64_t seed, int batches)
{
    const GenshinGachaStrategy strategy;
    GenshinPityState state;
    SplitMix64Source source(seed);
    GachaTrace trace;
    trace.items.reserve(static_cast<std::size_t>(batches) * 10);
    trace.states.reserve(static_cast<std::size_t>(batches));
    for (int batch = 0; batch < batches; ++batch) {
        const GenshinPullOutcome outcome = strategy.pullMany(state, 10, source);
        for (const GenshinItem &item : outcome.items) {
            trace.items.push_back(item.name + "|" + std::to_string(static_cast<int>(item.rarity)) + "|" +
                                  (item.isFeatured ? "1" : "0") + "|" + (item.isCapturingRadiance ? "1" : "0"));
        }
        trace.states.push_back(std::to_string(state.pity5) + "," + std::to_string(state.pity4) + "," +
                               (state.guaranteedUP ? "1" : "0") + "," + std::to_string(state.radianceCounter) + "," +
                               std::to_string(state.totalPulls));
    }
    trace.calls = source.calls();
    return trace;
}

}  // namespace

TEST_CASE("The same seed and initial state reproduce an identical 10,000-pull trace", "[gacha][determinism]") {
    const GachaTrace first = runTrace(0x5EED1300ULL, 1000);
    const GachaTrace second = runTrace(0x5EED1300ULL, 1000);
    const GachaTrace other = runTrace(0x5EED1301ULL, 1000);

    REQUIRE(first.items.size() == 10000);
    REQUIRE(first.states.size() == 1000);
    REQUIRE(first.items == second.items);
    REQUIRE(first.states == second.states);
    REQUIRE(first.calls == second.calls);
    REQUIRE(first.calls > 10000);

    // 不同种子必须走出不同轨迹，避免测试空转。
    REQUIRE(other.items.size() == 10000);
    REQUIRE(other.items != first.items);

    // 全 3★ / 4★ / 5★ 均出现过，且最后的累计抽数正确。
    std::size_t fiveItems = 0;
    std::size_t fourItems = 0;
    std::size_t threeItems = 0;
    for (const std::string &record : first.items) {
        if (record.find("|5|") != std::string::npos) {
            ++fiveItems;
        } else if (record.find("|4|") != std::string::npos) {
            ++fourItems;
        } else if (record.find("|3|") != std::string::npos) {
            ++threeItems;
        }
    }
    REQUIRE(fiveItems > 0);
    REQUIRE(fourItems > 0);
    REQUIRE(threeItems > 0);
    REQUIRE(fiveItems + fourItems + threeItems == 10000);
    REQUIRE(first.states.back().size() > 6);
    REQUIRE(first.states.back().substr(first.states.back().size() - 6) == ",10000");
}

// ---------------------------------------------------------------------------
// 大保底、硬保底不变式（对抗序列 + 多种子）
// ---------------------------------------------------------------------------

TEST_CASE("Constant maximum rolls still force 5-stars at pulls 90 and 180 and 4-stars every tenth pull",
          "[gacha][pity][adversarial]") {
    const GenshinGachaStrategy strategy;
    GenshinPityState state;
    MaxRollSource source;
    std::vector<GenshinItem> items;
    std::vector<int> fivePositions;
    std::vector<int> fourPositions;
    std::vector<int> featuredFivePositions;

    for (int pull = 1; pull <= 180; ++pull) {
        const GenshinItem item = strategy.pullOne(state, source);
        items.push_back(item);
        REQUIRE_FALSE(item.isCapturingRadiance);
        if (item.rarity == GenshinRarity::Five) {
            fivePositions.push_back(pull);
            if (item.isFeatured) {
                featuredFivePositions.push_back(pull);
            }
        } else if (item.rarity == GenshinRarity::Four) {
            fourPositions.push_back(pull);
        }
    }

    REQUIRE(fivePositions == std::vector<int>{90, 180});
    REQUIRE(featuredFivePositions == std::vector<int>{180});
    std::vector<int> expectedFourPositions;
    for (int pull = 10; pull <= 80; pull += 10) {
        expectedFourPositions.push_back(pull);
    }
    for (int pull = 100; pull <= 170; pull += 10) {
        expectedFourPositions.push_back(pull);
    }
    REQUIRE(fourPositions == expectedFourPositions);

    // 第 1 抽 3★ 名称索引 999999 % 8 == 7；第 10 抽 4★ 名称索引 999999 % 5 == 4；
    // 第 90 抽歪后常驻 5★ 名称索引 999999 % 3 == 0；第 180 抽大保底 UP。
    requireItem(items[0], threeName(7), GenshinRarity::Three, false, false);
    requireItem(items[9], fourName(4), GenshinRarity::Four, false, false);
    requireItem(items[89], fiveName(0), GenshinRarity::Five, false, false);
    requireItem(items[179], up5Name(), GenshinRarity::Five, true, false);
    // 第 90 抽歪 → c = 1；第 180 抽大保底不改连歪计数 → 抽后 c 仍为 1。
    requireState(state, 0, 0, false, 1, 180);

    // 随机消费总数：5★ 骰 180 + 非 5★ 的 4★ 骰 178 + 名称索引 179（162 个 3★ + 16 个 4★ + 1 个歪的 5★）
    // + 1 次歪的 50/50 骰 = 538。
    REQUIRE(source.calls() == 538);
}

TEST_CASE("Every 180-pull window from a fresh state contains a featured 5-star and respects the hard pities",
          "[gacha][guarantee][statistics]") {
    const GenshinGachaStrategy strategy;

    for (const bool radianceEnabled : {true, false}) {
        GenshinGachaConfig config;
        config.capturingRadianceEnabled = radianceEnabled;

        for (std::uint64_t seed = 1; seed <= 60; ++seed) {
            GenshinPityState state;
            SplitMix64Source source(seed * 0x9E3779B97F4A7C15ULL + 0x1300ULL);
            std::size_t fiveCount = 0;
            std::size_t featuredCount = 0;
            std::size_t fourCount = 0;
            std::size_t threeCount = 0;
            int gap5 = 0;

            for (int pull = 1; pull <= 180; ++pull) {
                const GenshinPityState before = state;
                const GenshinItem item = strategy.pullOne(state, source, config);
                ++gap5;

                if (item.rarity == GenshinRarity::Five) {
                    gap5 = 0;
                    ++fiveCount;
                    if (item.isFeatured) {
                        ++featuredCount;
                    }
                    REQUIRE(state.pity5 == 0);
                    REQUIRE(state.pity4 == 0);
                } else if (item.rarity == GenshinRarity::Four) {
                    ++fourCount;
                } else {
                    ++threeCount;
                }

                REQUIRE(state.pity5 >= 0);
                REQUIRE(state.pity5 <= 89);
                REQUIRE(state.pity4 >= 0);
                REQUIRE(state.pity4 <= 9);
                REQUIRE(state.radianceCounter >= 0);
                REQUIRE(state.radianceCounter <= 3);
                REQUIRE(state.totalPulls == pull);
                REQUIRE(gap5 <= 89);

                // 5★ 硬保底：第 90 抽必出 5★。
                if (before.pity5 == 89) {
                    REQUIRE(item.rarity == GenshinRarity::Five);
                }
                // 4★ 硬保底：第 10 抽必出 4★ 或 5★（5★ 会重置 4★ 保底）。
                if (before.pity4 == 9) {
                    REQUIRE(item.rarity != GenshinRarity::Three);
                }
                // 大保底：guaranteedUP 生效时的 5★ 必为 UP 且不是明光；未出 5★ 则继续保留。
                if (before.guaranteedUP) {
                    if (item.rarity == GenshinRarity::Five) {
                        REQUIRE(item.isFeatured);
                        REQUIRE_FALSE(item.isCapturingRadiance);
                        REQUIRE_FALSE(state.guaranteedUP);
                        // 大保底不是 50/50：连歪计数保持不变。
                        REQUIRE(state.radianceCounter == before.radianceCounter);
                    } else {
                        REQUIRE(state.guaranteedUP);
                    }
                }
                // 非 5★ 抽不会改变大保底或连歪计数。
                if (item.rarity != GenshinRarity::Five) {
                    REQUIRE(state.radianceCounter == before.radianceCounter);
                    REQUIRE(state.guaranteedUP == before.guaranteedUP);
                }
                // 非大保底 5★：明光触发 → c = 1；否则按 50/50 胜负 max(0,c-1) / min(3,c+1)。
                if (item.rarity == GenshinRarity::Five && !before.guaranteedUP && !item.isCapturingRadiance) {
                    if (item.isFeatured) {
                        REQUIRE(state.radianceCounter == std::max(0, before.radianceCounter - 1));
                    } else {
                        REQUIRE(state.radianceCounter == std::min(3, before.radianceCounter + 1));
                    }
                }
                // 歪了必定进入大保底。
                if (item.rarity == GenshinRarity::Five && !item.isFeatured) {
                    REQUIRE(state.guaranteedUP);
                }
                // 明光只随 5★ 出现，触发后计数为 1、无大保底。
                if (item.isCapturingRadiance) {
                    REQUIRE(item.isFeatured);
                    REQUIRE(radianceEnabled);
                    REQUIRE(state.radianceCounter == 1);
                    REQUIRE_FALSE(state.guaranteedUP);
                }
                // 名称、稀有度与标记必须自洽。
                if (item.rarity == GenshinRarity::Five) {
                    if (item.isFeatured) {
                        REQUIRE(item.name == up5Name());
                    } else {
                        REQUIRE(containsName(GenshinGachaStrategy::standardFiveStarNames(), item.name));
                    }
                } else if (item.rarity == GenshinRarity::Four) {
                    REQUIRE(containsName(GenshinGachaStrategy::fourStarNames(), item.name));
                    REQUIRE_FALSE(item.isFeatured);
                    REQUIRE_FALSE(item.isCapturingRadiance);
                } else {
                    REQUIRE(containsName(GenshinGachaStrategy::threeStarNames(), item.name));
                    REQUIRE_FALSE(item.isFeatured);
                    REQUIRE_FALSE(item.isCapturingRadiance);
                }
            }

            // 180 抽内至少两次 5★（最坏 90 / 180），且至少一次 UP（大保底 180 抽内必 UP）。
            REQUIRE(fiveCount >= 2);
            REQUIRE(featuredCount >= 1);
            REQUIRE(fourCount + fiveCount + threeCount == 180);
            REQUIRE(state.totalPulls == 180);
        }
    }
}

// ---------------------------------------------------------------------------
// 状态 normalize
// ---------------------------------------------------------------------------

TEST_CASE("normalize clamps pity, radiance and totalPull counters", "[gacha][state]") {
    {
        GenshinPityState state;
        state.pity5 = -7;
        state.pity4 = -2;
        state.radianceCounter = -3;
        state.totalPulls = -5;
        state.guaranteedUP = true;
        state.normalize();
        requireState(state, 0, 0, true, 0, 0);
    }
    {
        GenshinPityState state;
        state.pity5 = 90;
        state.pity4 = 10;
        state.radianceCounter = 4;
        state.totalPulls = 7;
        state.normalize();
        requireState(state, 89, 9, false, 3, 7);
    }
    {
        GenshinPityState state;
        state.pity5 = 100000;
        state.pity4 = 100000;
        state.radianceCounter = 100000;
        state.totalPulls = 100000;
        state.normalize();
        requireState(state, 89, 9, false, 3, 100000);
    }
    // 合法范围内的值保持不变。
    {
        GenshinPityState state;
        state.pity5 = 89;
        state.pity4 = 9;
        state.radianceCounter = 3;
        state.totalPulls = 12345;
        state.guaranteedUP = true;
        state.normalize();
        requireState(state, 89, 9, true, 3, 12345);
    }
    {
        GenshinPityState state;
        state.pity5 = 0;
        state.pity4 = 0;
        state.radianceCounter = 0;
        state.totalPulls = 0;
        state.normalize();
        requireState(state, 0, 0, false, 0, 0);
    }
    // 多次 normalize 是幂等的。
    {
        GenshinPityState state;
        state.pity5 = 90;
        state.pity4 = 12;
        state.radianceCounter = 9;
        state.totalPulls = -4;
        state.normalize();
        const GenshinPityState once = state;
        state.normalize();
        requireState(state, once.pity5, once.pity4, once.guaranteedUP, once.radianceCounter, once.totalPulls);
        requireState(state, 89, 9, false, 3, 0);
    }
}

TEST_CASE("pullOne normalizes out-of-range state after the pull", "[gacha][state]") {
    const GenshinGachaStrategy strategy;

    // 超界 pity5 = 500 → 候选保底 501 → 5★ 必出；超界 c = 500 → c >= 3 直接触发明光；
    // 抽后全部归位到合法范围。
    {
        GenshinPityState state;
        state.pity5 = 500;
        state.pity4 = 500;
        state.radianceCounter = 500;
        state.totalPulls = 42;
        SequenceSource source({roll(999'999)});
        const GenshinItem item = strategy.pullOne(state, source);
        requireItem(item, up5Name(), GenshinRarity::Five, true, true);
        requireState(state, 0, 0, false, 1, 43);
        REQUIRE(source.calls() == 1);
    }
    // 负的保底 / 明光计数在抽后夹回 0；负的 5★ 候选按基础概率处理。
    {
        GenshinPityState state;
        state.pity5 = -100;
        state.pity4 = -100;
        state.radianceCounter = -100;
        state.totalPulls = 0;
        SequenceSource source({roll(999'999), roll(999'999), nameRaw(8, 0)});
        const GenshinItem item = strategy.pullOne(state, source);
        requireItem(item, threeName(0), GenshinRarity::Three, false, false);
        requireState(state, 0, 0, false, 0, 1);
        REQUIRE(source.calls() == 3);
    }
}

// ---------------------------------------------------------------------------
// 百万抽统计
// ---------------------------------------------------------------------------

TEST_CASE("One million pulls match the consolidated 5-star and 4-star rates", "[gacha][statistics]") {
    const GenshinGachaStrategy strategy;
    GenshinGachaConfig config;  // 默认启用捕获明光
    GenshinPityState state;
    SplitMix64Source source(0x5EED1300ULL);

    constexpr std::size_t kPulls = 1'000'000;
    const std::vector<std::string> &fiveStarNames = GenshinGachaStrategy::standardFiveStarNames();
    const std::vector<std::string> &fourStarNames = GenshinGachaStrategy::fourStarNames();
    const std::vector<std::string> &threeStarNames = GenshinGachaStrategy::threeStarNames();

    std::size_t five = 0;
    std::size_t four = 0;
    std::size_t three = 0;
    std::size_t featuredFive = 0;
    std::size_t radianceFive = 0;
    std::size_t featuredNameCount = 0;
    std::array<std::size_t, 3> standardCounts{};
    std::array<std::size_t, 5> fourCounts{};
    std::array<std::size_t, 8> threeCounts{};
    std::size_t maxPity4 = 0;
    int maxGap5 = 0;
    int gap5 = 0;
    bool catalogOk = true;
    bool flagsOk = true;

    for (std::size_t pull = 0; pull < kPulls; ++pull) {
        const GenshinItem item = strategy.pullOne(state, source, config);
        ++gap5;

        if (item.rarity == GenshinRarity::Five) {
            ++five;
            gap5 = 0;
            // 5★ 状态不变式：明光必为 UP 且 c = 1、无大保底；歪必进大保底；普通 UP 必无大保底。
            if (item.isCapturingRadiance &&
                (!item.isFeatured || state.radianceCounter != 1 || state.guaranteedUP)) {
                flagsOk = false;
            }
            if (!item.isFeatured && !state.guaranteedUP) {
                flagsOk = false;
            }
            if (item.isFeatured && !item.isCapturingRadiance && state.guaranteedUP) {
                flagsOk = false;
            }
            if (item.isFeatured) {
                ++featuredFive;
                if (item.name == up5Name()) {
                    ++featuredNameCount;
                } else {
                    flagsOk = false;
                }
                if (item.isCapturingRadiance) {
                    ++radianceFive;
                }
            } else {
                if (item.isCapturingRadiance) {
                    flagsOk = false;
                }
                const int index = nameIndex(fiveStarNames, item.name);
                if (index < 0) {
                    catalogOk = false;
                } else {
                    ++standardCounts[static_cast<std::size_t>(index)];
                }
            }
        } else if (item.rarity == GenshinRarity::Four) {
            ++four;
            if (item.isFeatured || item.isCapturingRadiance) {
                flagsOk = false;
            }
            const int index = nameIndex(fourStarNames, item.name);
            if (index < 0) {
                catalogOk = false;
            } else {
                ++fourCounts[static_cast<std::size_t>(index)];
            }
        } else if (item.rarity == GenshinRarity::Three) {
            ++three;
            if (item.isFeatured || item.isCapturingRadiance) {
                flagsOk = false;
            }
            const int index = nameIndex(threeStarNames, item.name);
            if (index < 0) {
                catalogOk = false;
            } else {
                ++threeCounts[static_cast<std::size_t>(index)];
            }
        } else {
            flagsOk = false;
        }

        maxPity4 = std::max(maxPity4, static_cast<std::size_t>(state.pity4));
        maxGap5 = std::max(maxGap5, gap5);
        if (state.pity5 < 0 || state.pity5 > 89 || state.pity4 < 0 || state.pity4 > 9 ||
            state.radianceCounter < 0 || state.radianceCounter > 3) {
            flagsOk = false;
        }
    }

    REQUIRE(catalogOk);
    REQUIRE(flagsOk);
    REQUIRE(five + four + three == kPulls);
    REQUIRE(state.totalPulls == static_cast<int>(kPulls));

    const double rate5 = static_cast<double>(five) / static_cast<double>(kPulls);
    const double rate4 = static_cast<double>(four) / static_cast<double>(kPulls);
    const double rate3 = static_cast<double>(three) / static_cast<double>(kPulls);

    // 契约 5.1 的统计容差：5★ 1.45%–1.80%，4★ 11.5%–14.5%。
    REQUIRE(rate5 >= 0.0145);
    REQUIRE(rate5 <= 0.0180);
    REQUIRE(rate4 >= 0.115);
    REQUIRE(rate4 <= 0.145);
    REQUIRE(rate3 >= 0.84);
    REQUIRE(rate3 <= 0.875);

    // 保底不变式：4★ 硬保底必然被触发；5★ 连续未出不超过 89 抽（第 90 抽必出）。
    REQUIRE(maxPity4 == 9);
    REQUIRE(maxGap5 <= 89);

    // 大保底 + 捕获明光使长期 UP 占比约 70%（明显高于仅 50/50 的 2/3 下界）；
    // 所有 UP 都使用同一名称；明光只出现在 UP 上，且在正常抽卡中可达。
    REQUIRE(featuredFive * 3 >= five * 2);
    REQUIRE(featuredNameCount == featuredFive);
    REQUIRE(radianceFive <= featuredFive);
    REQUIRE(radianceFive > 0);

    // 名称分布：每个目录项都被抽到，且与均匀选择没有显著偏差。
    std::size_t standardTotal = 0;
    for (const std::size_t count : standardCounts) {
        REQUIRE(count > 0);
        standardTotal += count;
    }
    REQUIRE(standardTotal == five - featuredFive);
    const double expectedStandard = static_cast<double>(standardTotal) / 3.0;
    for (const std::size_t count : standardCounts) {
        REQUIRE(std::abs(static_cast<double>(count) - expectedStandard) <= expectedStandard * 0.15);
    }

    std::size_t fourTotal = 0;
    for (const std::size_t count : fourCounts) {
        REQUIRE(count > 0);
        fourTotal += count;
    }
    REQUIRE(fourTotal == four);
    const double expectedFour = static_cast<double>(fourTotal) / 5.0;
    for (const std::size_t count : fourCounts) {
        REQUIRE(std::abs(static_cast<double>(count) - expectedFour) <= expectedFour * 0.10);
    }

    std::size_t threeTotal = 0;
    for (const std::size_t count : threeCounts) {
        REQUIRE(count > 0);
        threeTotal += count;
    }
    REQUIRE(threeTotal == three);
    const double expectedThree = static_cast<double>(threeTotal) / 8.0;
    for (const std::size_t count : threeCounts) {
        REQUIRE(std::abs(static_cast<double>(count) - expectedThree) <= expectedThree * 0.10);
    }
}
