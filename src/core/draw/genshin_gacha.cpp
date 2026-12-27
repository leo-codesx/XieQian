#include "xieqian/core/draw/genshin_gacha.h"

#include <algorithm>
#include <cmath>
#include <cstdint>
#include <limits>
#include <utility>

namespace xieqian::core {
namespace {

// 概率用百万分之一（micro）整数掷骰：r = uniformBelow(random, 1'000'000)，
// 命中条件 r < llround(rate * 1'000'000)，避免浮点比较的边界歧义。
constexpr std::int64_t kRateMicro = 1'000'000;
constexpr std::int64_t kHalfMicro = 500'000;

std::uint64_t microThreshold(double rate)
{
    if (!(rate > 0.0)) {
        return 0;
    }
    const long long micros = std::llround(rate * static_cast<double>(kRateMicro));
    if (micros <= 0) {
        return 0;
    }
    if (micros >= kRateMicro) {
        return static_cast<std::uint64_t>(kRateMicro);
    }
    return static_cast<std::uint64_t>(micros);
}

// 用 uniformBelow 从非空名称目录中选一个；目录为空时回退到空串（正常不会发生）。
const std::string &pickName(RandomSource &random, const std::vector<std::string> &names)
{
    static const std::string kEmpty;
    if (names.empty()) {
        return kEmpty;
    }
    const auto index = static_cast<std::size_t>(uniformBelow(random, static_cast<std::uint64_t>(names.size())));
    return names[index];
}

// 固定消费顺序的 50/50 掷骰：r50 < 500'000 为 UP。
bool rollHalf(RandomSource &random)
{
    return uniformBelow(random, static_cast<std::uint64_t>(kRateMicro)) < static_cast<std::uint64_t>(kHalfMicro);
}

// 保底候选抽数 = 已抽数 + 1；对合法范围（0..89 / 0..9）与直接 +1 等价，
// 对极端越界值做饱和以避免有符号溢出（随后仍由 normalize() 收口）。
int nextPityCandidate(int value)
{
    return value >= std::numeric_limits<int>::max() ? std::numeric_limits<int>::max() : value + 1;
}

// 连歪计数调整：与 max(0, c-1) / min(3, c+1) 在合法范围（0..3）等价，越界时无溢出。
int decrementedCounter(int value)
{
    return value <= 0 ? 0 : value - 1;
}

int incrementedCounter(int value)
{
    return value >= 3 ? 3 : value + 1;
}

}  // namespace

void GenshinPityState::normalize()
{
    pity5 = std::clamp(pity5, 0, GenshinGachaStrategy::kHardPity5 - 1);
    pity4 = std::clamp(pity4, 0, GenshinGachaStrategy::kHardPity4 - 1);
    radianceCounter = std::clamp(radianceCounter, 0, 3);
    totalPulls = std::max(0, totalPulls);
}

double GenshinGachaStrategy::rate5ForPity(int candidatePity)
{
    const double baseRate = static_cast<double>(kBaseRate5Permille) / 1000.0;
    double rate = baseRate;
    if (candidatePity > kSoftPityStart) {
        rate = baseRate + static_cast<double>(candidatePity - kSoftPityStart) * kSoftPityStep;
    }
    if (candidatePity >= kHardPity5) {
        rate = 1.0;
    }
    return rate;
}

double GenshinGachaStrategy::rate4ForPity(int candidatePity)
{
    if (candidatePity >= kHardPity4) {
        return 1.0;
    }
    return static_cast<double>(kBaseRate4Permille) / 1000.0;
}

const std::string &GenshinGachaStrategy::featuredFiveStarName()
{
    static const std::string kName = "鎏金·上上签";
    return kName;
}

const std::vector<std::string> &GenshinGachaStrategy::standardFiveStarNames()
{
    static const std::vector<std::string> kNames = {"青玉·鸿运签", "朱砂·锦鲤签", "黛蓝·星河签"};
    return kNames;
}

const std::vector<std::string> &GenshinGachaStrategy::fourStarNames()
{
    static const std::vector<std::string> kNames = {"青玉·如意签", "鎏金·顺遂签", "朱砂·欢喜签", "黛蓝·澄心签",
                                                    "青玉·相逢签"};
    return kNames;
}

const std::vector<std::string> &GenshinGachaStrategy::threeStarNames()
{
    static const std::vector<std::string> kNames = {"素笺·平安签", "素笺·清欢签", "素笺·从容签", "素笺·自在签",
                                                    "素笺·如愿签", "素笺·知足签", "素笺·常乐签", "素笺·圆满签"};
    return kNames;
}

GenshinItem GenshinGachaStrategy::pullOne(GenshinPityState &state, RandomSource &random,
                                          const GenshinGachaConfig &config) const
{
    // 0. 演示强制：不消耗任何随机数，直接产出 5★ UP + 明光；保底清零、大保底解除、连歪计数置 1。
    if (config.demoForceRadiance) {
        GenshinItem demoItem;
        demoItem.name = featuredFiveStarName();
        demoItem.rarity = GenshinRarity::Five;
        demoItem.isFeatured = true;
        demoItem.isCapturingRadiance = true;
        state.pity5 = 0;
        state.pity4 = 0;
        state.guaranteedUP = false;
        state.radianceCounter = 1;
        if (state.totalPulls < std::numeric_limits<int>::max()) {
            ++state.totalPulls;
        }
        state.normalize();
        return demoItem;
    }

    // 契约流程：pity5 / pity4 先各 +1 作为本次候选保底抽数；不做额外前置 normalize，
    // 由末尾 normalize() 收口（与契约“每次 pullOne 后 totalPulls++、normalize()”一致）。
    const int pity5 = nextPityCandidate(state.pity5);
    const int pity4 = nextPityCandidate(state.pity4);

    // 1. 5★ 判定：无论是否命中都恰好消耗 1 个 uniformBelow(1'000'000)。
    const std::uint64_t roll5 = uniformBelow(random, static_cast<std::uint64_t>(kRateMicro));
    const bool hitFive = roll5 < microThreshold(rate5ForPity(pity5));

    GenshinItem item;
    if (hitFive) {
        bool featured = false;
        bool capturing = false;

        if (state.guaranteedUP) {
            // 大保底：必为 UP；不是 50/50 判定，不掷 50/50、不掷明光骰，也不改动连歪计数。
            featured = true;
            capturing = false;
            state.guaranteedUP = false;
        } else {
            const int counter = state.radianceCounter;
            // 捕获明光：仅在启用明光且 c>=2 时判定；c>=3 不掷骰直接触发，c==2 掷一次 50% 明光骰。
            // 未启用明光时不掷明光骰；连歪计数仍按 50/50 胜负维护。
            bool radianceTriggered = false;
            if (config.capturingRadianceEnabled && counter >= 2) {
                if (counter >= 3) {
                    radianceTriggered = true;
                } else {
                    radianceTriggered = rollHalf(random);
                }
            }

            if (radianceTriggered) {
                featured = true;
                capturing = true;
                state.radianceCounter = 1;
                state.guaranteedUP = false;
            } else {
                featured = rollHalf(random);
                if (featured) {
                    state.radianceCounter = decrementedCounter(counter);
                    state.guaranteedUP = false;
                } else {
                    state.radianceCounter = incrementedCounter(counter);
                    state.guaranteedUP = true;
                }
            }
        }

        item.rarity = GenshinRarity::Five;
        item.isFeatured = featured;
        item.isCapturingRadiance = capturing;
        // 仅非 UP 且未触发明光时消耗一次名称选择；UP / 明光直接取固定名称。
        item.name = featured ? featuredFiveStarName() : pickName(random, standardFiveStarNames());

        state.pity5 = 0;
        state.pity4 = 0;
    } else {
        // 2. 未中 5★ 才掷 4★：同样恰好消耗 1 个 uniformBelow(1'000'000)。
        const std::uint64_t roll4 = uniformBelow(random, static_cast<std::uint64_t>(kRateMicro));
        const bool hitFour = roll4 < microThreshold(rate4ForPity(pity4));

        if (hitFour) {
            item.rarity = GenshinRarity::Four;
            item.isFeatured = false;
            item.isCapturingRadiance = false;
            item.name = pickName(random, fourStarNames());
            state.pity4 = 0;
            state.pity5 = pity5;
        } else {
            item.rarity = GenshinRarity::Three;
            item.isFeatured = false;
            item.isCapturingRadiance = false;
            item.name = pickName(random, threeStarNames());
            state.pity4 = pity4;
            state.pity5 = pity5;
        }
    }

    if (state.totalPulls < std::numeric_limits<int>::max()) {
        ++state.totalPulls;
    }
    state.normalize();
    return item;
}

GenshinPullOutcome GenshinGachaStrategy::pullMany(GenshinPityState &state, int count, RandomSource &random,
                                                  const GenshinGachaConfig &config) const
{
    const int pulls = std::clamp(count, 1, 10);
    GenshinPullOutcome outcome;
    outcome.items.reserve(static_cast<std::size_t>(pulls));

    for (int index = 0; index < pulls; ++index) {
        // 仅第一抽应用 demoForceRadiance；其余抽恢复普通流程。
        GenshinGachaConfig pullConfig = config;
        if (index > 0) {
            pullConfig.demoForceRadiance = false;
        }
        GenshinItem item = pullOne(state, random, pullConfig);
        outcome.maxRarity = std::max(outcome.maxRarity, static_cast<int>(item.rarity));
        outcome.hasFeatured = outcome.hasFeatured || item.isFeatured;
        outcome.hasCapturingRadiance = outcome.hasCapturingRadiance || item.isCapturingRadiance;
        outcome.items.push_back(std::move(item));
    }

    outcome.state = state;
    return outcome;
}

}  // namespace xieqian::core
