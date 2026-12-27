#pragma once

#include <string>
#include <vector>

#include "xieqian/core/draw/draw_engine.h"

namespace xieqian::core {

// 祈愿稀有度：枚举值直接对应 QML / 持久化里的 3 / 4 / 5，顺序不可改动。
enum class GenshinRarity : int { Three = 3, Four = 4, Five = 5 };

struct GenshinItem {
    std::string name;
    GenshinRarity rarity = GenshinRarity::Three;
    bool isFeatured = false;
    bool isCapturingRadiance = false;
};

// 祈愿保底状态。normalize() 把各计数夹到合法范围，加载持久化数据/抽后调用。
struct GenshinPityState {
    int pity5 = 0;               // 距上次 5★ 的已抽数（0..89）
    int pity4 = 0;               // 距上次 4★ 的已抽数（0..9）
    bool guaranteedUP = false;   // 下次 5★ 必为 UP（大保底）
    int radianceCounter = 0;     // 连续歪计数（0..3）
    int totalPulls = 0;          // 累计祈愿次数
    void normalize();            // 夹紧到合法范围
};

struct GenshinPullOutcome {
    std::vector<GenshinItem> items;
    GenshinPityState state;  // 抽后状态
    int maxRarity = 3;
    bool hasFeatured = false;
    bool hasCapturingRadiance = false;
};

struct GenshinGachaConfig {
    bool capturingRadianceEnabled = true;
    bool demoForceRadiance = false;  // 仅演示：本次 pull 的第一抽强制明光 5★（不消耗随机数）
};

// 原神式祈愿策略：独立于转盘与名单，只通过 RandomSource 取随机数，不抛异常。
//
// 随机消费顺序固定（每次 pullOne）：
//   0. 演示强制（config.demoForceRadiance）：不消耗随机数，直接产出 5★ UP + 明光；
//   1. 5★ 判定：uniformBelow(random, 1'000'000) 与 llround(rate5ForPity(pity5) * 1'000'000) 比较；
//   2. 未中 5★ 时 4★ 判定：uniformBelow(random, 1'000'000) 与 llround(rate4ForPity(pity4) * 1'000'000) 比较；
//   3. 5★：大保底直接 UP（不掷 50/50，不改连歪计数）；否则启用明光且 c>=2 时才掷明光骰
//      （c>=3 不掷骰直接触发）→ 未触发则掷 50/50 → 非 UP 才用 uniformBelow(random, n) 选常驻 5★ 名称；
//      4★ / 3★：用 uniformBelow(random, n) 选名称；
//   4. 每次抽后 totalPulls++ 并 normalize()。
// 大保底不是 50/50 判定：连歪计数只由非大保底的 50/50 胜负调整；触发明光后计数为 1。
class GenshinGachaStrategy
{
public:
    static constexpr int kBaseRate5Permille = 6;   // 0.600%
    static constexpr int kBaseRate4Permille = 51;  // 5.100%
    static constexpr int kSoftPityStart = 73;      // 第 73 抽仍 0.6%，第 74 抽起 +6%
    static constexpr int kHardPity5 = 90;
    static constexpr int kHardPity4 = 10;
    static constexpr double kSoftPityStep = 0.06;

    // candidatePity = state.pity5 + 1；第 73 抽仍为基础概率，>= 90 为 1.0。
    static double rate5ForPity(int candidatePity);
    // candidatePity = state.pity4 + 1；第 10 抽为 1.0。
    static double rate4ForPity(int candidatePity);

    GenshinItem pullOne(GenshinPityState &state, RandomSource &random,
                        const GenshinGachaConfig &config = {}) const;
    // count 夹到 1..10；逐个 pullOne；items 顺序即抽取顺序；汇总 maxRarity / hasFeatured /
    // hasCapturingRadiance；outcome.state 为抽后状态。
    GenshinPullOutcome pullMany(GenshinPityState &state, int count, RandomSource &random,
                                const GenshinGachaConfig &config = {}) const;

    static const std::string &featuredFiveStarName();
    static const std::vector<std::string> &standardFiveStarNames();
    static const std::vector<std::string> &fourStarNames();
    static const std::vector<std::string> &threeStarNames();
};

}  // namespace xieqian::core
