#include "xieqian/core/draw/draw_engine.h"

#include <algorithm>
#include <cmath>
#include <limits>
#include <utility>

namespace xieqian::core {

DrawEngine::DrawEngine(std::mt19937_64 rng) : rng_(std::move(rng)) {}

std::optional<std::string> DrawEngine::drawOne(const Roster &roster)
{
    const std::vector<Participant> winners = draw(roster.enabledParticipants(), 1, DrawStrategy::Random);
    if (winners.empty()) {
        return std::nullopt;
    }
    return winners.front().name;
}

std::vector<std::string> DrawEngine::drawMultiple(const Roster &roster, std::size_t count)
{
    std::vector<std::string> winners;
    const std::vector<Participant> candidates = roster.enabledParticipants();
    // size_t → int 的窄化在超大请求下会变成负数（实现定义行为），先夹到 int 上限；
    // 再由 draw() 按候选人数量截断，保证“请求数大于人数时返回全部”的语义不变。
    const auto requested = static_cast<int>(
        std::min<std::size_t>(count, static_cast<std::size_t>(std::numeric_limits<int>::max())));
    const std::vector<Participant> picked = draw(candidates, requested, DrawStrategy::Random);
    winners.reserve(picked.size());
    for (const Participant &participant : picked) {
        winners.push_back(participant.name);
    }
    return winners;
}

std::vector<Participant> DrawEngine::draw(const std::vector<Participant> &pool, int count, DrawStrategy strategy)
{
    std::vector<Participant> winners;
    if (count <= 0 || pool.empty()) {
        return winners;
    }

    const auto wanted = std::min(static_cast<std::size_t>(count), pool.size());
    if (strategy == DrawStrategy::Weighted) {
        return drawWeighted(pool, wanted);
    }

    // 只移动索引，避免在大名单上复制 Participant；最后按索引回填中签者。
    std::vector<std::size_t> unseen;
    std::vector<std::size_t> seen;
    unseen.reserve(pool.size());
    if (strategy == DrawStrategy::NoRepeat) {
        seen.reserve(pool.size());
        for (std::size_t index = 0; index < pool.size(); ++index) {
            const auto id = participantId(pool[index]);
            const bool drawn = drawnIds_.count(id) > 0;
            (drawn ? seen : unseen).push_back(index);
        }
    } else {
        // 未识别的策略值（旧配置 / 非法枚举）一律按等概率处理，保证安全返回而不是崩溃。
        for (std::size_t index = 0; index < pool.size(); ++index) {
            unseen.push_back(index);
        }
    }

    std::shuffle(unseen.begin(), unseen.end(), rng_);
    std::shuffle(seen.begin(), seen.end(), rng_);

    winners.reserve(wanted);
    for (const std::size_t index : unseen) {
        if (winners.size() == wanted) {
            break;
        }
        winners.push_back(pool[index]);
    }
    for (const std::size_t index : seen) {
        if (winners.size() == wanted) {
            break;
        }
        winners.push_back(pool[index]);
    }

    if (strategy == DrawStrategy::NoRepeat) {
        for (const Participant &winner : winners) {
            drawnIds_.insert(participantId(winner));
        }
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
    std::shuffle(shuffled.begin(), shuffled.end(), rng_);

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
    std::shuffle(seats.begin(), seats.end(), rng_);
    return seats;
}

void DrawEngine::clearDrawnHistory()
{
    drawnIds_.clear();
}

bool DrawEngine::isDrawn(const Participant &participant) const
{
    return drawnIds_.count(participantId(participant)) > 0;
}

void DrawEngine::setDynamicWeights(bool enabled)
{
    dynamicWeights_ = enabled;
}

bool DrawEngine::dynamicWeights() const
{
    return dynamicWeights_;
}

std::vector<Participant> DrawEngine::drawWithWeights(const std::vector<Participant> &pool, int count,
                                                    const std::vector<double> &weights)
{
    if (count <= 0 || pool.empty()) {
        return {};
    }

    const auto wanted = std::min(static_cast<std::size_t>(count), pool.size());
    return drawWeighted(pool, wanted, &weights);
}

std::vector<Participant> DrawEngine::drawWeighted(const std::vector<Participant> &pool, std::size_t count,
                                                  const std::vector<double> *weights)
{
    std::vector<Participant> remaining = pool;
    std::vector<Participant> winners;
    winners.reserve(count);

    // 显式权重与 remaining 同步删除，避免抽走一人后下标错位到别人身上
    std::vector<double> remainingWeights;
    if (weights != nullptr) {
        remainingWeights.reserve(pool.size());
        for (std::size_t index = 0; index < pool.size(); ++index) {
            const double weight = index < weights->size() ? (*weights)[index] : 0.0;
            remainingWeights.push_back(std::isfinite(weight) ? std::max(0.0, weight) : 0.0);
        }
    }

    std::uniform_real_distribution<double> unit(0.0, 1.0);
    const auto weightOf = [this, weights, &remainingWeights](std::size_t index, const Participant &participant) {
        if (weights != nullptr) {
            return remainingWeights[index];
        }
        // 非有限权重（NaN/Inf）与负数一律按 0 处理：既符合“非法权重按 0”的契约，
        // 也避免单个坏值污染总和、把整轮采样拖回等概率兜底。
        const double weight = dynamicWeights_ ? dynamicWeight(participant) : participant.weight;
        return std::isfinite(weight) ? std::max(0.0, weight) : 0.0;
    };

    // 权重总和低于该阈值即视为“全部衰减到 0”：轮盘采样在总和为 0 时永远
    // 抽不出人，而 exp(-drawCount/3) 反复相乘后可能先下溢成 0 或 NaN。
    constexpr double kMinTotalWeight = 1e-9;

    while (winners.size() < count && !remaining.empty()) {
        double totalWeight = 0.0;
        bool weightsUsable = true;
        for (std::size_t index = 0; index < remaining.size(); ++index) {
            const double weight = weightOf(index, remaining[index]);
            if (!std::isfinite(weight) || weight < 0.0) {
                weightsUsable = false;
                break;
            }
            totalWeight += weight;
        }

        std::size_t picked = remaining.size() - 1;
        if (!weightsUsable || !std::isfinite(totalWeight) || totalWeight <= kMinTotalWeight) {
            std::uniform_int_distribution<std::size_t> uniform(0, remaining.size() - 1);
            picked = uniform(rng_);
        } else {
            double cursor = unit(rng_) * totalWeight;
            for (std::size_t index = 0; index < remaining.size(); ++index) {
                const double weight = weightOf(index, remaining[index]);
                if (cursor < weight) {
                    picked = index;
                    break;
                }
                cursor -= weight;
            }
        }

        winners.push_back(remaining[picked]);
        remaining.erase(remaining.begin() + static_cast<std::ptrdiff_t>(picked));
        if (weights != nullptr) {
            remainingWeights.erase(remainingWeights.begin() + static_cast<std::ptrdiff_t>(picked));
        }
    }
    return winners;
}

}  // namespace xieqian::core
