---
status: approved
issue: 30
intent: intent/2026-12-10-30-shared-model.md
---

# Spec: one shared collection for the bar and the menu

## Design

### Split

A new singleton, `HerdrStore.qml` (registered in `qmldir` next to
`HerdrActions`), owns **collection**. `HerdrModel.qml` keeps **view state** and
reads the data from the store. `HerdrActions` (#33) already shows that one
singleton is shared by the bar's and the menu's separate component trees, which
is what lets the menu work with no bar widget (the reason in `Menu.qml:17`).

| Moves to `HerdrStore` (one copy) | Stays in each `HerdrModel` |
| --- | --- |
| Processes:<br>• `listProc`, `hostPolls`<br>• the `hc events` subscription<br>• `appListProc`<br>• the `herdr.json` `FileView` | `host` binding; `opened` / `pinned` / `remote` (per surface) |
| Timers:<br>• poll, coalesce, watchdog, backoff<br>• settle after an action | `cursor`, `cursorPlaced`, `navRows`, `bestRow`, `moveCursor`, `activateCursor` |
| Data:<br>• `localSessions`, `hostNames`, `hostSessions`, `hostState`<br>• `appSessions`, `appHostSessions`, `appMachines`<br>• `hcAvailable`, `appStale`, `appDirty`, `appSubLive`, `appError`, `appErrors`, `appErrorCount`<br>• `reachable`, `errorText`, `pollGen`, `appGen`, the backoff counters | Confirm state (`confirmTarget`, `confirmAction`, `confirmOpen`, `confirmAgent`), the prompt and new-session requests, `actionError` |
| Parsers and appliers:<br>• `applyPayload`, `applyHostPayload`, `applyAppList`, `applyHosts`, `parseHosts`<br>• `appLine`, `appSubExited`, `appSubStartFailed` | Every formatting function: `sessionLabel`, `agentColor`, `tooltipText`, `appConfigLine`, … |
| Attention: `attentionKey`, `wantingBefore`, `blinkExpired`, so every bar blinks the same | Text scale (already shared through its file; left as is) |

`HerdrModel` keeps its public names as bindings to the store. Examples:
`readonly property var appErrors: HerdrStore.appErrors`, and `sessions`, which
`rebuild()` builds from the store's local data plus, for a `remote` surface, the
host and remote app data. Because the names stay, `Card.qml`, `Menu.qml`,
`Panel.qml` and their tests need no change beyond wiring.

`rebuild()` stays per surface, because the scope differs per surface. It runs
when the store signals `changed()`, and it still keeps the cursor on the same
row key across re-sorts.

### Demand

The store collects for its consumers. A model registers on creation with
`HerdrStore.attach(token, remote)` and reports `opened` changes. It detaches on
destruction. The store then derives:

- **local list poll:** 3 s if any consumer is open; otherwise 5 s while anything
  is blocked or working, else 20 s. This is today's `pollInterval()`, taken over
  all consumers.
- **`hc events`:** one subscription while at least one consumer is attached.
  `app-list` runs on events, and on the poll while any consumer is open
  (#34's P2).
- **remote hosts:** polled only while at least one *remote* consumer is open.
  When the last one closes, every ssh poll stops and `pollGen++` drops answers
  still in flight, as `onOpenedChanged` does today. `hostState` resets on each
  remote opening, as today.
- **no consumers:** everything stops. This happens only if the widget is
  removed and the menu is never summoned.

Collection does not depend on which surface started it. A bar on an unplugged
monitor detaches, and the others keep the store running.

### Tests

- `tests/session-actions.cjs` extracts functions from `HerdrModel.qml` by
  source. The collection functions it tests (`applyAppList`, `appSubExited`,
  `applyHosts`, …) move to `HerdrStore.qml`, so their tests read that file.
- New cases:
  - two attached consumers share one subscription and one list process;
  - a remote consumer opening starts host polls, and closing the last one stops
    them;
  - detaching the consumer that attached first keeps collection running;
  - both views get the same `appErrors` and counts from one `applyAppList`.
- `tests/ui-*.cjs` and `tests/qml-load.sh` are updated for the new file.

## Alternatives rejected

- **The bar's model shared with the menu by reference.** These are separate
  component trees, so the menu would break on machines without the bar widget.
- **One `hc events` reader, with everything else kept per model.** This removes
  only part of the duplication and leaves the bars able to disagree on the polled
  data.
- **Moving view state into the store too.** Cursors and confirms must stay per
  surface. That is the issue's own constraint.

## Risks

- **Size of the refactor**, about 1,500 lines touched by moves. Mitigation:
  - a move-first commit with no logic change, then the demand logic;
  - every existing test stays green at each step.
- **Regressions in the #20–#34 behaviours** (timeouts, stale marks, the event
  watchdog and backoff, generation guards, app errors, remote-only-while-open).
  Their tests move with the code. The microVM runs the #23/#34 live checks again.
- **A surface that attaches while collection is mid-flight** must get the
  current data at once, not after the next poll. `rebuild()` runs on attach.
- **Singleton lifetime across a shell restart:** the store is created fresh with
  the engine, as `HerdrActions` is.

## Verification

- `node tests/*.cjs`, `bash tests/herdr-sessions.sh`, shellcheck and
  `tests/qml-load.sh` pass. CI is green.
- microVM (`nixarchy-desktop` with **two outputs**, herdr-app plus hc):
  - **one collection:** `pgrep -c -f 'hc events'` is 1 with two bars plus the
    menu open; it was 3 before;
  - **the bars agree:** both bars show the same badge and rows after a status
    change;
  - **per-surface state:** the menu's cursor and confirm are independent of the
    pinned card's;
  - **the #34 checks:** app config error line, sub-agent peek, Enter focus;
  - **remote scope:** with `herdr.json` listing a host, the menu shows remote
    rows and the bar does not; no ssh after the menu closes;
  - **hot-plug:** removing one output keeps the other bar updating.
