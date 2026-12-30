// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include <algorithm>
#include <string>
#include <utility>

namespace plz::find_next_state {

template <class DecisionList, class SkipList>
void restoreSkipUndo(const DecisionList& decisions, SkipList& skips) {
    skips.clear();
    for (const auto& decision : decisions)
        if (decision.action == "Skipped") skips.push_back(decision.ref);
}

template <class Change, class Persist, class Rollback>
bool applyAndPersist(Change&& change, Persist&& persist, Rollback&& rollback) {
    change();
    if (persist()) return true;
    rollback();
    return false;
}

// Restore one Find Next decision and its related collections as a single
// durable operation. The caller owns UI/cache side effects through the two
// callbacks; failed persistence restores every in-memory collection first.
template <class DecisionList, class SkipList, class PickList, class Persist, class Rollback>
bool restoreDecision(DecisionList& decisions, SkipList& skips, PickList& picks,
                     const std::string& ref, bool removeSavedPick,
                     Persist&& persist, Rollback&& rollback) {
    if (std::none_of(decisions.begin(), decisions.end(), [&](const auto& decision) {
            return decision.ref == ref;
        }))
        return false;

    auto previousDecisions = decisions;
    auto previousSkips = skips;
    auto previousPicks = picks;

    return applyAndPersist(
        [&] {
            decisions.erase(std::remove_if(decisions.begin(), decisions.end(), [&](const auto& decision) {
                return decision.ref == ref;
            }), decisions.end());
            skips.erase(std::remove(skips.begin(), skips.end(), ref), skips.end());
            if (removeSavedPick)
                picks.erase(std::remove_if(picks.begin(), picks.end(), [&](const auto& pick) {
                    return pick.ref == ref;
                }), picks.end());
        },
        std::forward<Persist>(persist),
        [&] {
            decisions = std::move(previousDecisions);
            skips = std::move(previousSkips);
            picks = std::move(previousPicks);
            rollback();
        });
}

template <class DecisionList, class SkipList, class Persist, class Rollback>
bool clearSkipped(DecisionList& decisions, SkipList& skips,
                  Persist&& persist, Rollback&& rollback) {
    auto previousDecisions = decisions;
    auto previousSkips = skips;
    return applyAndPersist(
        [&] {
            decisions.erase(std::remove_if(decisions.begin(), decisions.end(), [](const auto& decision) {
                return decision.action == "Skipped";
            }), decisions.end());
            skips.clear();
        },
        std::forward<Persist>(persist),
        [&] {
            decisions = std::move(previousDecisions);
            skips = std::move(previousSkips);
            rollback();
        });
}

} // namespace plz::find_next_state
