#pragma once

#include <cstddef>
#include <optional>
#include <random>
#include <string>
#include <unordered_set>
#include <vector>

#include "xieqian/core/roster/roster.h"

namespace xieqian::core {

enum class DrawStrategy { Random, NoRepeat, Weighted };

class DrawEngine
{
public:
    explicit DrawEngine(std::mt19937_64 rng);

    [[nodiscard]] std::optional<std::string> drawOne(const Roster &roster);

    // 不放回抽取：结果互不重复，请求数量超过可用人数时返回全部可用参与者。
    [[nodiscard]] std::vector<std::string> drawMultiple(const Roster &roster, std::size_t count);

    // 按策略从 pool 中抽取至多 count 名，结果互不重复；count 超过池容量时返回整个池。
    // 无法识别的策略值按 Random 处理；count 非正或池为空时返回空列表，不抛异常。
    [[nodiscard]] std::vector<Participant> draw(const std::vector<Participant> &pool, int count, DrawStrategy strategy);

    // 按调用方给出的权重抽取：weights 与 pool 一一对应，缺失或非法权重按 0 处理；
    // 全部权重为 0 时退回等概率，保证池非空时仍能选出结果。
    [[nodiscard]] std::vector<Participant> drawWithWeights(const std::vector<Participant> &pool, int count,
                                                           const std::vector<double> &weights);

    // 随机分组：打乱名单后均匀分配，各组人数差不超过 1，余数优先补到靠前的组；
    // groupCount 超过池容量时按池容量分组，groupCount 非正或池为空时返回空列表。
    [[nodiscard]] std::vector<std::vector<Participant>> randomGroup(const std::vector<Participant> &pool,
                                                                     int groupCount);

    // 随机排座位：返回打乱顺序后的名单副本，原池顺序不变。
    [[nodiscard]] std::vector<Participant> randomSeat(const std::vector<Participant> &pool);

    // NoRepeat 策略下累积的中签记录，清空名单时应同步重置。
    void clearDrawnHistory();

    [[nodiscard]] bool isDrawn(const Participant &participant) const;

    // 动态权重模式：按 drawCount / streak 衰减权重；关闭时使用 participant.weight。
    void setDynamicWeights(bool enabled);
    [[nodiscard]] bool dynamicWeights() const;

private:
    [[nodiscard]] std::vector<Participant> drawWeighted(const std::vector<Participant> &pool, std::size_t count,
                                                        const std::vector<double> *weights = nullptr);

    std::mt19937_64 rng_;
    // 已中签集合：千人名单下“每人查一次”不能是线性扫描
    std::unordered_set<std::string> drawnIds_;
    bool dynamicWeights_ = false;
};

}  // namespace xieqian::core
