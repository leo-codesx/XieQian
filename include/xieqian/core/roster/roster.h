#pragma once

#include <cstddef>
#include <cstdint>
#include <string>
#include <vector>

namespace xieqian::core {

// 权重统一使用千分位整数（milli）：1.0 = 1000，2.5 = 2500。
// 抽奖层用整数前缀和 + 二分定位，彻底避免浮点累加导致的边界漂移与模偏差。
using Weight = std::int64_t;
inline constexpr Weight kWeightScale = 1000;
// 有效权重下限：权重列的有效正数（如 0.01）按千分位四舍五入后不低于 100。
inline constexpr Weight kMinWeightMilli = 100;
// 有效权重上限：单个参与者最多 1000.0，防止极端值把总权重推高到危险量级。
inline constexpr Weight kMaxWeightMilli = 1000000;

struct Participant {
    std::string name;
    std::string studentId;
    std::string group;
    bool enabled = true;
    // 千分位整数权重，默认 1000（即 1.0）；0 表示加权抽奖时跳过该参与者。
    Weight weight = kWeightScale;
};

// 参与者标识：学号优先，缺学号时使用姓名。
[[nodiscard]] std::string participantId(const Participant &participant);

class Roster
{
public:
    void add(Participant participant);
    void add(std::string name, bool enabled = true);
    void clear();

    // 下标越界时静默忽略（不抛异常）。
    void setEnabled(std::size_t index, bool enabled);
    // 非法 / 负值按 0 存储（0 表示加权抽奖跳过），超过 kMaxWeightMilli 夹到上限；越界下标静默忽略。
    void setWeight(std::size_t index, Weight weight);

    // 按下标移除参与者；下标越界时返回 false。
    bool removeAt(std::size_t index);

    [[nodiscard]] std::size_t size() const;
    // 越界时返回静态空参与者（name 为空），不抛 std::out_of_range。
    [[nodiscard]] const Participant &at(std::size_t index) const;
    [[nodiscard]] std::vector<Participant> enabledParticipants() const;

private:
    std::vector<Participant> participants_;
};

}  // namespace xieqian::core
