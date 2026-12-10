---
status: approved
issue: 30
author: olafkfreund
---

# Intent: one shared collection for the bar and the menu

## Problem

Every bar button (one per monitor) and the summoned menu run their own
`HerdrModel` (`Panel.qml:54`, `Menu.qml:101`). Each model collects on its own:

- it runs its own `hc events` subscription;
- it polls `herdr-sessions list` and `app-list` on its own timers;
- it keeps its own copy of the rows.

On p620 (2 monitors) that is 3 `hc events` subscriptions and 3 sets of polls for
the same data (measured 2026-12-10). It grows with every monitor. The copies can
briefly disagree: one bar shows an agent as blocked while the other still shows
it working. The badge count can differ between monitors for a poll interval.

Actions were already moved into a shared singleton in #33 (`HerdrActions.qml`).
Collection was deferred from #23 (U12).

## Proposed outcome

- One collection per scope, whatever the number of monitors:
  - one `hc events` subscription;
  - one local poll;
  - while the menu is open, one remote read.
- All bar buttons show the same rows and badge at the same moment.
- Each surface keeps its own view state: cursor, keyboard focus, confirm
  overlay, open/closed and the prompt input.
- Scopes stay as today. The bar shows this machine only. The menu adds remote
  machines, read only while it is open.
- The summoned menu still works on a machine whose bar does not carry the widget
  (the reason `Menu.qml:17` gives for owning its own model today).
- No visible change in behaviour apart from the bars agreeing.

## Affected users and systems

- `HerdrModel.qml` (about 1,500 lines; collection and view state are mixed today),
  `Panel.qml`, `Menu.qml`, `qmldir`, and the model tests (`tests/session-actions.cjs`,
  `tests/ui-model.cjs`).
- p620 and razer after deploy.

## Constraints

- No regression in the #20–#34 behaviour:
  - timeouts and stale handling;
  - identity-based cursor;
  - hc event coalescing and the watchdog;
  - the app config errors;
  - the remote-only-while-open rule.
- Collection must not stop when the surface that started it closes, or when
  monitors are added or removed.
- Live checks only in a disposable microVM with two outputs.
- This is the largest of the three tasks, so it goes last, after #31 and #29.

## Open questions

1. **Answered (owner approval, 2026-12-10): yes, do it.** Is the gain worth a refactor of this size? On two monitors it saves two
   subscriptions and two sets of polls, and ends the brief disagreement between
   bars. Proposed: yes, because the split also makes `HerdrModel` smaller and
   easier to test. The alternative is to close #30 as not worth it.
