// SPDX-License-Identifier: GPL-3.0-or-later
#include "../native/find_next_state.hpp"

#include <cassert>
#include <string>
#include <vector>

namespace {
struct Decision { std::string ref, action; };
struct Pick { std::string ref; };
using Decisions = std::vector<Decision>;
using Skips = std::vector<std::string>;
using Picks = std::vector<Pick>;

void failedGenericMutationRollsBack() {
    std::string family = "Watch";
    bool deckDirty = false;
    bool rolledBack = false;

    bool persisted = plz::find_next_state::applyAndPersist(
        [&] { family = "Listen"; deckDirty = true; },
        [] { return false; },
        [&] { family = "Watch"; deckDirty = false; rolledBack = true; });

    assert(!persisted && rolledBack);
    assert(family == "Watch" && !deckDirty);
}

void skippedUndoRestoresInHistoryOrder() {
    Decisions decisions{{"evo://plex/i:1", "Hidden"}, {"evo://plex/i:2", "Skipped"},
                        {"evo://plex/i:3", "Saved"}, {"evo://plex/i:4", "Skipped"}};
    Skips skips{"evo://plex/stale"};

    plz::find_next_state::restoreSkipUndo(decisions, skips);

    assert((skips == Skips{"evo://plex/i:2", "evo://plex/i:4"}));
}

void successfulGenericMutationCommits() {
    std::string family = "Watch";
    bool rolledBack = false;

    bool persisted = plz::find_next_state::applyAndPersist(
        [&] { family = "Listen"; },
        [] { return true; },
        [&] { rolledBack = true; });

    assert(persisted && !rolledBack && family == "Listen");
}

void failedRestoreRollsBackEveryCollection() {
    Decisions decisions{{"evo://plex/i:1", "Saved"}, {"evo://plex/i:2", "Hidden"}};
    Skips skips{"evo://plex/i:1"};
    Picks picks{{"evo://plex/i:1"}, {"evo://plex/i:3"}};
    const auto originalDecisions = decisions;
    const auto originalSkips = skips;
    const auto originalPicks = picks;
    bool persisted = false;
    bool rolledBack = false;

    bool restored = plz::find_next_state::restoreDecision(
        decisions, skips, picks, "evo://plex/i:1", true,
        [&] { persisted = true; return false; },
        [&] { rolledBack = true; });

    assert(!restored && persisted && rolledBack);
    assert(decisions.size() == originalDecisions.size());
    assert(decisions[0].ref == originalDecisions[0].ref && decisions[0].action == "Saved");
    assert(decisions[1].ref == originalDecisions[1].ref && decisions[1].action == "Hidden");
    assert(skips == originalSkips);
    assert(picks.size() == originalPicks.size());
    assert(picks[0].ref == originalPicks[0].ref && picks[1].ref == originalPicks[1].ref);
}

void successfulHiddenRestoreKeepsSavedPicks() {
    Decisions decisions{{"evo://plex/i:1", "Hidden"}};
    Skips skips{"evo://plex/i:2"};
    Picks picks{{"evo://plex/i:1"}, {"evo://plex/i:3"}};
    bool persisted = false;
    bool rolledBack = false;

    bool restored = plz::find_next_state::restoreDecision(
        decisions, skips, picks, "evo://plex/i:1", false,
        [&] { persisted = true; return true; },
        [&] { rolledBack = true; });

    assert(restored && persisted && !rolledBack);
    assert(decisions.empty());
    assert((skips == Skips{"evo://plex/i:2"}));
    assert(picks.size() == 2 && picks[0].ref == "evo://plex/i:1" && picks[1].ref == "evo://plex/i:3");
}

void successfulSkipUndoRemovesOnlyItsUndoEntry() {
    Decisions decisions{{"evo://plex/i:1", "Skipped"}};
    Skips skips{"evo://plex/i:1", "evo://plex/i:2"};
    Picks picks{{"evo://plex/i:3"}};

    bool restored = plz::find_next_state::restoreDecision(
        decisions, skips, picks, "evo://plex/i:1", false,
        [] { return true; }, [] {});

    assert(restored && decisions.empty());
    assert((skips == Skips{"evo://plex/i:2"}));
    assert(picks.size() == 1 && picks[0].ref == "evo://plex/i:3");
}

void successfulSavedRestoreRemovesOnlyItsPick() {
    Decisions decisions{{"evo://plex/i:1", "Saved"}};
    Skips skips{"evo://plex/i:1"};
    Picks picks{{"evo://plex/i:1"}, {"evo://plex/i:2"}};

    bool restored = plz::find_next_state::restoreDecision(
        decisions, skips, picks, "evo://plex/i:1", true,
        [] { return true; }, [] {});

    assert(restored && decisions.empty() && skips.empty());
    assert(picks.size() == 1 && picks[0].ref == "evo://plex/i:2");
}

void failedClearSkippedRestoresHistoryAndUndoList() {
    Decisions decisions{{"evo://plex/i:1", "Skipped"}, {"evo://plex/i:2", "Hidden"}};
    Skips skips{"evo://plex/i:1"};
    bool rolledBack = false;

    bool restored = plz::find_next_state::clearSkipped(
        decisions, skips, [] { return false; }, [&] { rolledBack = true; });

    assert(!restored && rolledBack);
    assert(decisions.size() == 2 && decisions[0].action == "Skipped" && decisions[1].action == "Hidden");
    assert((skips == Skips{"evo://plex/i:1"}));
}

void successfulClearSkippedPreservesHiddenHistory() {
    Decisions decisions{{"evo://plex/i:1", "Skipped"}, {"evo://plex/i:2", "Hidden"}};
    Skips skips{"evo://plex/i:1"};

    bool restored = plz::find_next_state::clearSkipped(
        decisions, skips, [] { return true; }, [] {});

    assert(restored && skips.empty());
    assert(decisions.size() == 1 && decisions[0].ref == "evo://plex/i:2" && decisions[0].action == "Hidden");
}

void missingDecisionDoesNotPersist() {
    Decisions decisions{{"evo://plex/i:1", "Hidden"}};
    Skips skips;
    Picks picks;
    bool persisted = false;
    bool rolledBack = false;

    bool restored = plz::find_next_state::restoreDecision(
        decisions, skips, picks, "evo://plex/i:missing", false,
        [&] { persisted = true; return true; },
        [&] { rolledBack = true; });

    assert(!restored && !persisted && !rolledBack);
    assert(decisions.size() == 1 && decisions[0].ref == "evo://plex/i:1");
}
} // namespace

int main() {
    skippedUndoRestoresInHistoryOrder();
    failedGenericMutationRollsBack();
    successfulGenericMutationCommits();
    failedRestoreRollsBackEveryCollection();
    successfulHiddenRestoreKeepsSavedPicks();
    successfulSkipUndoRemovesOnlyItsUndoEntry();
    successfulSavedRestoreRemovesOnlyItsPick();
    failedClearSkippedRestoresHistoryAndUndoList();
    successfulClearSkippedPreservesHiddenHistory();
    missingDecisionDoesNotPersist();
}
