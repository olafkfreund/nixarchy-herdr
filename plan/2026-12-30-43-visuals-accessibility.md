---
status: draft
issue: 43
# coders: none. The steps share Card.qml, so the manager does them in one session.
reviewers:
  - codex          # plan review: agent-team is on and the steps are standard
  - codex (diff)   # diff review by a provider that did not write the code
tiers:
  1: "standard — new state and text logic with node tests"
  2: "standard — the list's model changes; checked headless"
  3: "standard — new drawing for status, checked by node and headless tests"
  4: "standard — new dialog in front of kill and delete, with a test for every key"
  5: "standard — screen-reader names, checked headless"
  6: "light — README and version, checked by the existing suites"
files:
  - Card.qml
  - ConfirmOverlay.qml
  - HerdrModel.qml
  - HerdrStore.qml
  - Menu.qml
  - Panel.qml
  - README.md
  - manifest.json
  - tests/*
  - plan/2026-12-30-43-visuals-accessibility.md
dependencies: []
---

# Plan: clear states, shapes and labels

## Why

- An empty card always says "No herdr sessions", also while it is still loading,
  when herdr is not installed, and when a host did not answer.
- A host's state is one of four small marks in the title (`● ○ … –`) that nothing
  explains.
- In the rows and on the bar badge, only colour tells "needs you" from "done".
- **The list jumps to the top on every poll.** Each poll replaces the list, which
  resets the scroll position and rebuilds every visible row. Measured with
  Quickshell 0.3.2: scrolled to 500, back at 0 after one update. An open card
  polls every three seconds.
- The kill dialog ignores the text size and does not scroll, so many names run
  off the card (found in #41).
- A screen reader gets no text for errors, replies, host states or an empty list.

## Proposed outcome

- **O1.** An empty card says which case it is: loading, no sessions, herdr not installed, or hosts that did not answer.
- **O2.** The menu shows each host with a word for its state, and the reason when it failed.
- **O3.** Every status has its own shape in the rows, and the badge has a different shape when an agent needs you.
- **O4.** A poll keeps the scroll position, and the menu selects a row when the first sessions come from a remote host.
- **O5.** Long errors wrap to three lines in the bar panel too.
- **O6.** The confirm dialog follows the text size, scrolls when it is long, and always shows its buttons.
- **O7.** Errors, replies, host states, session rows and the empty text have screen-reader names.

## Design

**Empty text.** `HerdrStore` gets `listed` (the first local answer is in) and
`herdrMissing` (from the script's `missing`). One function, `emptyText()`, picks
the first that is true:

| Case | Text |
|---|---|
| Local list failed | nothing; the error line says it |
| No local answer yet | Looking for sessions… |
| A host is still being asked | Waiting for razer, p620… |
| A host failed | No sessions found. Some hosts did not answer. |
| herdr missing here, no hosts | herdr is not installed on this machine. |
| Otherwise, in the menu | No herdr sessions. Press n to start one. |
| Otherwise, in the panel | No herdr sessions. |

**Hosts.** A block under the title, in the menu only. Hosts that answered or are
still being asked share one wrapped line; each failed host gets its own line in
the warning colour. The marks leave the title, and host failures leave the error
line, so nothing is said twice. A mistake in `herdr.json` stays in the error line.

**Shapes.** One function, `statusMark(status)`:

| Status | Mark |
|---|---|
| needs you | ▲ |
| error | ✕ |
| done | ✓ |
| working | ● |
| ready | ○ |
| unknown | ? |
| stopped session | – |

The marks sit in a fixed-width box, so titles stay in one column. They are drawn
at the caption size, because the present dot is too small to show a shape. The
badge has square corners when an agent needs you and is round otherwise.

**List.** `Card.qml` gives the ListView a Quickshell `ScriptModel` with
`objectProp: "rowId"`, and `rebuild()` puts `sessionKey` in `rowId`. Tested on
0.3.2: the scroll position stays, rows get their new data, and removed or moved
rows are followed. In `rebuild()`, the cursor counts as placed only once there is
a row.

**Dialog.** `ConfirmOverlay.qml` draws its own dialog. The shell's one takes no
text size and cannot scroll. It keeps the same look, the same keys and the same
`dialog.selectedIndex`, so both callers stay as they are. Cancel stays selected
first. Up, Down, Page Up and Page Down scroll the text; the buttons stay below it.

**Rejected**

- Scaling the shell's dialog: the text would grow, but still not scroll.
- Cutting the list to "and 40 more": #41 promises that everyone is named.
- Saving and restoring the scroll position by hand: more code, and rows would
  still be rebuilt.
- One line per host always: ten hosts would push the sessions away.
- Drawn icons: every mark is ordinary text that the installed fonts have.

**Risks**

- The dialog no longer follows later changes to the shell's own one. It uses the
  shell's colours and sizes, so themes keep working.
- Failed hosts take height from the list. The list keeps its minimum of 40.

## Done when

| Outcome | Proven by | When |
|---|---|---|
| O1 each empty case has its own text | `tests/ui-model.cjs` and `tests/card-view.sh` | pre-merge |
| O2 hosts have a word and a reason | `tests/session-actions.cjs` and `tests/card-view.sh` | pre-merge |
| O3 status by shape | `tests/ui-model.cjs`, `tests/ui-panel.cjs` and the screenshots of step 3 | pre-merge |
| O4 scroll and first row survive a poll | `tests/card-view.sh` and `tests/session-actions.cjs` | pre-merge |
| O5 errors wrap in both surfaces | `tests/ui-card.cjs` | pre-merge |
| O6 the dialog scales, scrolls and keeps its buttons | `tests/card-view.sh` | pre-merge |
| O7 names are set | `tests/card-view.sh` | pre-merge |
| O7 names reach the desktop's accessibility tree | a check of the live menu after the pin update | post-merge |

## Steps

1. `HerdrStore.qml:571-607`, `HerdrModel.qml:657-667, 849-885`, `Card.qml:259-310, 795-815`:
   empty text, host lines and wrapping (O1, O2, O5).
   - `listed` and `herdrMissing` in the store, set in `applyPayload`, forwarded by
     the model.
   - `emptyText()`, `hostLines()` (`{text, bad}` per line) and `hostWord(host)`:
     running, nothing running, checking, not installed, or the reason.
   - `hostBox` in the card between the rule and `staleBox`, counted in `chrome`.
   - `titleText()` without the marks, `errorLine()` without the host reasons.
   - The error and config lines wrap to three lines in both surfaces.

   → verify by `node tests/ui-model.cjs`, `node tests/session-actions.cjs` and
   `node tests/ui-card.cjs`
   Deps: none
   Traps: `chrome` must count every visible part, or the list overflows the card;
   the #42 cases that expect host reasons in `errorLine()` move to `hostLines()`
   Skills: none
2. `Card.qml:312-335`, `HerdrModel.qml:279-334`: the list keeps its place (O4).
   - `ScriptModel` with `objectProp: "rowId"`; `rebuild()` copies each row with
     its `rowId`.
   - `cursorPlaced` only when there are rows.
   - New `tests/card-view.sh` and `.qml`: the real `Card.qml` in the installed
     shell's modules, headless, with a fake `herdr-sessions`. First cases: scroll,
     update, same place and new data; a row removed; two rows with the same key.

   → verify by `bash tests/card-view.sh` and `node tests/session-actions.cjs`
   Deps: 1
   Traps: `showRow` uses `itemAtIndex`, so the index must still match `sessions`;
   a host can send the same name twice; a remote row keeps its empty `kind` (#41)
   Skills: none
3. `HerdrModel.qml:47, 798-850`, `Card.qml:372-390, 562-600`, `Panel.qml:225-265`:
   shapes (O3).
   - `statusMark(status)` and `sessionMark(session)`, in place of `iconDot`.
   - The fixed-width box in both rows. The blinking stays on the mark.
   - Badge corners: square when `blockedCount` is above 0 or the app mark shows.
   - Screenshots from `tests/card-view.sh` in a dark and a light theme, at text
     sizes 0.8 and 1.6. The manager looks at each one.

   → verify by `node tests/ui-model.cjs`, `node tests/ui-panel.cjs`,
   `node tests/ui-contrast.cjs` and `bash tests/card-view.sh`
   Deps: 2
   Traps: `cleanTitle` strips `●` from titles, which must not touch the marks
   Skills: none
4. `ConfirmOverlay.qml`: the dialog (O6).
   - Message in a Flickable with a scroll bar, buttons fixed below, height never
     past the card. Sizes follow `textScale`.
   - `handleKey`: Esc cancels; Left, Right, Tab, h and l switch; Enter answers;
     Up, Down, Page Up and Page Down scroll. Any other key does nothing.
   - Cases in `tests/card-view.sh`: 500 names in a small card with both buttons
     inside it; each key; Cancel selected on every opening, also after Confirm was
     selected before.

   → verify by `bash tests/card-view.sh`, `bash tests/qml-load.sh`,
   `node tests/session-actions.cjs` and `node tests/legacy-menu.cjs`
   Deps: 2
   Traps: this stands in front of kill and delete, so a click outside must cancel
   and nothing may confirm by default; the text stays plain, never markup
   Skills: none
5. `Card.qml`, `Menu.qml:560-576`, `ConfirmOverlay.qml`: names (O7).
   - Error line as an alert; host lines, empty text and reply as text; the dialog
     with its message; its buttons as buttons.
   - A session row also says "2 needs you" or "stopped".
   - The marks are not read out, because the word is already in the row's name.

   → verify by `bash tests/card-view.sh`
   Deps: 1, 3, 4
   Traps: `Accessible.name` of the reply is an agent's screen text: plain, and the
   script already limits its size
   Skills: none
6. `README.md`, `manifest.json`: the marks and host lines. Version 1.7.0.

   → verify by all suites under Tests
   Deps: 5
   Traps: none
   Skills: none

## Post-merge

1. After the owner updates the plugin's pin: open the menu, check the marks on the
   real bar, and read the accessibility tree.

## Tests

Write each new case first and record it failing where the old code has the fault.
Fakes only.

- `bash tests/herdr-sessions.sh`: every line `ok`
- `for f in tests/*.cjs; do node "$f" || exit 1; done`: exit 0
- `tests/qml-load.sh`, `shared-store.sh`, `unload.sh`, `explain.sh`,
  `text-scale.sh`, `app-subscription.sh` and `card-view.sh`: exit 0
- `shellcheck bin/herdr-sessions bin/herdr-menu-keys tests/herdr-sessions.sh`:
  clean

## Rollback

Revert the merge commit. No stored data or settings change.

## Deviations

None yet.

## Evidence

None yet.

## Review triage

None yet.
