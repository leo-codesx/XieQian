#include "xieqian/core/roster/roster.h"

#include <algorithm>
#include <cmath>
#include <iterator>
#include <limits>
#include <utility>

namespace xieqian::core {

void Roster::add(Participant participant)
{
    participants_.push_back(std::move(participant));
}

void Roster::add(std::string name, bool enabled)
{
    Participant participant;
    participant.name = std::move(name);
    participant.enabled = enabled;
    participants_.push_back(std::move(participant));
}

void Roster::clear()
{
    participants_.clear();
}

void Roster::setEnabled(std::size_t index, bool enabled)
{
    // 越界下标静默忽略：QML 传来的行号可能滞后一帧，抛 std::out_of_range 会穿出事件循环。
    if (index >= participants_.size()) {
        return;
    }
    participants_[index].enabled = enabled;
}

void Roster::setWeight(std::size_t index, double weight)
{
    if (index >= participants_.size()) {
        return;
    }
    // 负值 / NaN / Inf 一律落 0：数据层先挡住非法权重，后续公式与采样不必再猜。
    participants_[index].weight = std::isfinite(weight) ? std::max(0.0, weight) : 0.0;
}

bool Roster::removeAt(std::size_t index)
{
    if (index >= participants_.size()) {
        return false;
    }

    participants_.erase(participants_.begin() + static_cast<std::ptrdiff_t>(index));
    return true;
}

std::string participantId(const Participant &participant)
{
    return participant.studentId.empty() ? participant.name : participant.studentId;
}

double dynamicWeight(const Participant &participant)
{
    const double base =
        std::isfinite(participant.weight) ? std::max(0.0, participant.weight) : 0.0;
    const double decay = std::exp(-static_cast<double>(participant.drawCount) / 3.0);
    const double streakFactor = std::max(0.1, 1.0 - static_cast<double>(participant.streak) * 0.2);
    const double weight = base * decay * streakFactor;
    // 极端 drawCount/streak 下乘法可能溢出为 Inf，或出现 0 * Inf 的 NaN；
    // 对外只返回有限非负值，否则总和变成 NaN 会让轮盘采样整轮退回等概率。
    return std::isfinite(weight) ? std::max(0.0, weight) : 0.0;
}

void Roster::recordWins(const std::vector<std::string> &winnerIds)
{
    for (Participant &participant : participants_) {
        const bool won = std::find(winnerIds.begin(), winnerIds.end(), participantId(participant)) !=
                         winnerIds.end();
        if (won) {
            // 防御 signed overflow（UB）：到顶后保持不动，不让累加溢出成为未定义行为。
            if (participant.drawCount < std::numeric_limits<int>::max()) {
                ++participant.drawCount;
            }
            if (participant.streak < std::numeric_limits<int>::max()) {
                ++participant.streak;
            }
        } else {
            participant.streak = 0;
        }
    }
}

void Roster::resetDrawStats()
{
    for (Participant &participant : participants_) {
        participant.drawCount = 0;
        participant.streak = 0;
    }
}

std::size_t Roster::size() const
{
    return participants_.size();
}

const Participant &Roster::at(std::size_t index) const
{
    // 越界返回静态空参与者而不是抛 std::out_of_range：给界面层一个可判定的安全值，
    // 调用方凭 name.empty() 识别未命中，异常不会穿出事件循环。
    static const Participant kOutOfRange;
    if (index >= participants_.size()) {
        return kOutOfRange;
    }
    return participants_[index];
}

std::vector<Participant> Roster::enabledParticipants() const
{
    std::vector<Participant> enabled;
    std::copy_if(participants_.begin(), participants_.end(), std::back_inserter(enabled),
                 [](const Participant &participant) { return participant.enabled; });
    return enabled;
}

}  // namespace xieqian::core
