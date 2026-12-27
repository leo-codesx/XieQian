#include <catch2/catch_test_macros.hpp>

#include <cstdint>
#include <limits>
#include <string>
#include <type_traits>
#include <vector>

#include "xieqian/core/roster/roster.h"

using xieqian::core::Participant;
using xieqian::core::Roster;
using xieqian::core::Weight;
using xieqian::core::kMaxWeightMilli;
using xieqian::core::kMinWeightMilli;
using xieqian::core::kWeightScale;
using xieqian::core::participantId;

namespace {

// 静态契约：权重是 int64 千分位整数；动态权重链路（drawCount/streak/recordWins/resetDrawStats）已移除。
template <typename T>
concept HasDrawCount = requires(T value) { value.drawCount; };

template <typename T>
concept HasStreak = requires(T value) { value.streak; };

template <typename T>
concept HasRecordWins = requires(T &value, const std::vector<std::string> &ids) { value.recordWins(ids); };

template <typename T>
concept HasResetDrawStats = requires(T &value) { value.resetDrawStats(); };

static_assert(std::is_same_v<Weight, std::int64_t>);
static_assert(kWeightScale == 1000);
static_assert(kMinWeightMilli == 100);
static_assert(kMaxWeightMilli == 1000000);
static_assert(std::is_same_v<decltype(Participant::weight), Weight>);
static_assert(!HasDrawCount<Participant>);
static_assert(!HasStreak<Participant>);
static_assert(!HasRecordWins<Roster>);
static_assert(!HasResetDrawStats<Roster>);

Participant makeParticipant(const std::string &name, Weight weight = kWeightScale)
{
    Participant participant;
    participant.name = name;
    participant.weight = weight;
    return participant;
}

}  // namespace

TEST_CASE("Roster starts empty", "[roster]") {
    Roster roster;

    REQUIRE(roster.size() == 0);
    REQUIRE(roster.enabledParticipants().empty());
}

TEST_CASE("Roster keeps insertion order and integer default weight", "[roster]") {
    Roster roster;
    roster.add("苏婉宁");
    roster.add("林砚舟");

    REQUIRE(roster.size() == 2);
    REQUIRE(roster.at(0).name == "苏婉宁");
    REQUIRE(roster.at(1).name == "林砚舟");
    REQUIRE(roster.at(0).enabled);
    REQUIRE(roster.at(1).enabled);
    // 默认权重是 1.0 的千分位整数表示，不再有浮点默认值。
    REQUIRE(roster.at(0).weight == 1000);
    REQUIRE(roster.at(1).weight == 1000);
}

TEST_CASE("Roster add(Participant) keeps every field", "[roster]") {
    Roster roster;
    Participant participant;
    participant.name = "苏婉宁";
    participant.studentId = "2023001";
    participant.group = "一组";
    participant.enabled = false;
    participant.weight = 2500;
    roster.add(participant);

    REQUIRE(roster.size() == 1);
    REQUIRE(roster.at(0).name == "苏婉宁");
    REQUIRE(roster.at(0).studentId == "2023001");
    REQUIRE(roster.at(0).group == "一组");
    REQUIRE_FALSE(roster.at(0).enabled);
    REQUIRE(roster.at(0).weight == 2500);
}

TEST_CASE("Disabled participants are excluded from candidates", "[roster]") {
    Roster roster;
    roster.add("苏婉宁");
    roster.add("林砚舟", false);
    roster.add("顾南乔");

    const auto initiallyEnabled = roster.enabledParticipants();
    REQUIRE(initiallyEnabled.size() == 2);
    REQUIRE(initiallyEnabled[0].name == "苏婉宁");
    REQUIRE(initiallyEnabled[1].name == "顾南乔");

    roster.setEnabled(1, true);
    REQUIRE(roster.enabledParticipants().size() == 3);

    roster.setEnabled(0, false);
    const auto afterDisable = roster.enabledParticipants();
    REQUIRE(afterDisable.size() == 2);
    REQUIRE(afterDisable[0].name == "林砚舟");
    REQUIRE(afterDisable[1].name == "顾南乔");
}

TEST_CASE("setEnabled silently ignores out-of-range indexes", "[roster]") {
    Roster roster;
    roster.add("苏婉宁");

    roster.setEnabled(1, false);
    roster.setEnabled(100, false);
    REQUIRE(roster.at(0).enabled);
}

TEST_CASE("setWeight stores integer milli weights", "[roster][weight]") {
    Roster roster;
    roster.add("苏婉宁");
    roster.add("林砚舟");
    roster.add("顾南乔");

    roster.setWeight(0, 2500);
    roster.setWeight(1, 1);
    roster.setWeight(2, kMaxWeightMilli);

    REQUIRE(roster.at(0).weight == 2500);
    // setWeight 只负责 [0, kMaxWeightMilli] 的夹紧；低于 CSV 下限的正数原样保留。
    REQUIRE(roster.at(1).weight == 1);
    REQUIRE(roster.at(2).weight == kMaxWeightMilli);
}

TEST_CASE("setWeight turns negative weights into zero", "[roster][weight]") {
    Roster roster;
    roster.add("苏婉宁");
    roster.add("林砚舟");
    roster.add("顾南乔");

    roster.setWeight(0, -1);
    roster.setWeight(1, -999999);
    roster.setWeight(2, std::numeric_limits<Weight>::min());

    REQUIRE(roster.at(0).weight == 0);
    REQUIRE(roster.at(1).weight == 0);
    REQUIRE(roster.at(2).weight == 0);
}

TEST_CASE("setWeight allows zero and clamps values above the upper bound", "[roster][weight]") {
    Roster roster;
    roster.add("苏婉宁");
    roster.add("林砚舟");
    roster.add("顾南乔");

    roster.setWeight(0, 0);
    roster.setWeight(1, kMaxWeightMilli + 1);
    roster.setWeight(2, std::numeric_limits<Weight>::max());

    REQUIRE(roster.at(0).weight == 0);
    REQUIRE(roster.at(1).weight == kMaxWeightMilli);
    REQUIRE(roster.at(2).weight == kMaxWeightMilli);
}

TEST_CASE("setWeight silently ignores out-of-range indexes", "[roster][weight]") {
    Roster roster;
    roster.add("苏婉宁");

    roster.setWeight(1, 2500);
    roster.setWeight(roster.size() + 5, -3);
    REQUIRE(roster.size() == 1);
    REQUIRE(roster.at(0).weight == 1000);
}

TEST_CASE("RemoveAt drops one participant and shifts the rest", "[roster]") {
    Roster roster;
    roster.add(makeParticipant("苏婉宁", 1000));
    roster.add(makeParticipant("林砚舟", 2000));
    roster.add(makeParticipant("顾南乔", 3000));

    REQUIRE(roster.removeAt(1));
    REQUIRE(roster.size() == 2);
    REQUIRE(roster.at(0).name == "苏婉宁");
    REQUIRE(roster.at(1).name == "顾南乔");
    REQUIRE(roster.at(0).weight == 1000);
    REQUIRE(roster.at(1).weight == 3000);

    REQUIRE_FALSE(roster.removeAt(5));
    REQUIRE(roster.size() == 2);
}

TEST_CASE("at returns a safe empty participant when out of range", "[roster]") {
    Roster roster;
    roster.add("苏婉宁");

    const Participant &outOfRange = roster.at(1);
    REQUIRE(outOfRange.name.empty());
    REQUIRE(outOfRange.enabled);
    REQUIRE(outOfRange.weight == kWeightScale);

    roster.clear();
    REQUIRE(roster.at(0).name.empty());
}

TEST_CASE("Clear removes all participants", "[roster]") {
    Roster roster;
    roster.add("苏婉宁");
    roster.clear();

    REQUIRE(roster.size() == 0);
    REQUIRE(roster.enabledParticipants().empty());
}

TEST_CASE("participantId prefers the student id and falls back to the name", "[roster]") {
    Participant withId;
    withId.name = "苏婉宁";
    withId.studentId = "2023001";
    REQUIRE(participantId(withId) == "2023001");

    Participant withoutId;
    withoutId.name = "林砚舟";
    REQUIRE(participantId(withoutId) == "林砚舟");

    Participant empty;
    REQUIRE(participantId(empty).empty());
}

TEST_CASE("enabledParticipants preserves order and weights", "[roster][weight]") {
    Roster roster;
    roster.add(makeParticipant("苏婉宁", 1000));
    roster.add(makeParticipant("林砚舟", 2000));
    roster.add(makeParticipant("顾南乔", 3000));
    roster.setEnabled(1, false);

    const auto enabled = roster.enabledParticipants();
    REQUIRE(enabled.size() == 2);
    REQUIRE(enabled[0].name == "苏婉宁");
    REQUIRE(enabled[0].weight == 1000);
    REQUIRE(enabled[1].name == "顾南乔");
    REQUIRE(enabled[1].weight == 3000);
}
