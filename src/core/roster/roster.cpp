#include "xieqian/core/roster/roster.h"

#include <algorithm>
#include <iterator>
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

void Roster::setWeight(std::size_t index, Weight weight)
{
    if (index >= participants_.size()) {
        return;
    }
    // 数据层先挡住非法权重：负值落 0（加权抽奖跳过），超过上限夹到 kMaxWeightMilli。
    // 0 是合法值（表示加权模式下排除该参与者），因此下限是 0 而不是 kMinWeightMilli。
    participants_[index].weight = std::clamp<Weight>(weight, Weight{0}, kMaxWeightMilli);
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
