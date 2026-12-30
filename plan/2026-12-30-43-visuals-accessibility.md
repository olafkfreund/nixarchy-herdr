---
status: approved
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

- When the local list works, an empty card says "No herdr sessions", also while it
  is still loading, when herdr is not installed, and when a host did not answer.
- A host's state is one of four small marks in the title (`● ○ … –`) that nothing
  explains.
- On the bar badge only colour tells "needs you" from "done". In the rows there is
  a word at the far right, but the marks on the left differ only in colour.
- **The list jumps to the top on every poll.** Each poll replaces the list, which
  resets the scroll position and rebuilds every visible row. Measured with
  Quickshell 0.3.2: scrolled to 500, back at 0 after one update. An open card
  polls every three seconds.
- The kill dialog ignores the text size and does not scroll, so many names run
  off the card (found in #41).
- Errors, replies, host states and the empty text have no name for a screen reader.

## Proposed outcome

- **O1.** An empty card says which case it is: loading, no sessions, herdr not installed, or hosts that did not answer.
- **O2.** The menu shows each host with a word for its state, and the reason when it failed.
- **O3.** Every status has its own shape in the rows, and the badge has a different shape when an agent needs you.
- **O4.** A poll keeps the scroll position, and the menu selects a row when the first sessions come from a remote host. The cursor, the `w` explanation and the blinking stay with their agent.
- **O5.** Long errors wrap to three lines in the bar panel too.
- **O6.** The confirm dialog follows the text size, scrolls when it is long, and always shows its buttons. Hovering never selects Kill.
- **O7.** Errors, replies, host states, session rows and the empty text have screen-reader names.
- **O8.** Those names reach the desktop's accessibility tree.

## Design

**Empty text.** `HerdrStore` gets `listed` and `appListed` (the first answer of
each local list is in, good or bad) and `herdrMissing` (from the script's
`missing`, set again by every local answer, so demo mode clears it). One function,
`emptyText()`, is used when no row is shown and picks the first case that is true:

| Case | Surface | Text |
|---|---|---|
| Local list failed | both | nothing; the error line says it |
| No local answer yet, or herdr missing and no desktop-app answer yet | both | Looking for sessions… |
| A host is still being asked | menu | Waiting for razer, p620… |
| A host failed | menu | No sessions found. Some hosts did not answer. |
| herdr missing, desktop app available | both | No agents in the desktop app. |
| herdr missing, hosts answered | menu | No sessions on your hosts. herdr is not installed here. |
| herdr missing | both | herdr is not installed on this machine. |
| Otherwise | menu | No herdr sessions. Press n to start one. |
| Otherwise | panel | No herdr sessions. |

- "Press n" never shows when herdr is missing, because `n` would then fail.
- The panel knows the host names but never asks the hosts, so host cases are for
  the menu only.
- A host without herdr counts as answered.
- With rows on screen there is no empty text. The host lines and the error line
  then say what is missing, for example a failed local list beside a good host.

**Hosts.** A block under the title, in the menu only. Hosts that answered or are
still being asked share one text of at most two lines. Up to three failed hosts get
one line each in the warning colour, and a last line says "and 4 more hosts did not
answer". So the block is never taller than six lines. Its screen-reader name holds
every host and reason. The marks leave the title, and host failures leave the error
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

Two rows with the same key are not possible in herdr, but a host could send them.
`rebuild()` then keeps the first and drops the rest. The cursor, the confirm check
and the drawing all look rows up by this key, so none can pick a different one.

**Dialog.** `ConfirmOverlay.qml` draws its own dialog. The shell's one takes no
text size and cannot scroll. It keeps the same look, the same keys and the same
`dialog.selectedIndex`, so both callers stay as they are. Cancel stays selected
first. Up, Down, Page Up and Page Down scroll the text; the buttons stay below it.

One difference is on purpose. In the shell's dialog, hovering a button selects it,
so a mouse resting where Kill appears turns the next Enter into a kill. Here
hovering only highlights. A click still answers.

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
- The host block takes up to six lines from the list. It is counted in `chrome`, and
  a small screen at text size 1.6 is one of the tests.

## Done when

| Outcome | Proven by | When |
|---|---|---|
| O1 each empty case has its own text | `tests/ui-model.cjs` and `tests/card-view.sh` | pre-merge |
| O2 hosts have a word and a reason | `tests/session-actions.cjs` and `tests/card-view.sh` | pre-merge |
| O3 status by shape | `tests/ui-model.cjs`, the badge rule in `tests/ui-panel.cjs`, and the screenshots of step 3 for the rows | pre-merge |
| O4 scroll, first row, cursor, explanation and blinking after a poll | `tests/card-view.sh` and `tests/session-actions.cjs` | pre-merge |
| O5 errors wrap in both surfaces | `tests/ui-card.cjs` | pre-merge |
| O6 the dialog scales, scrolls, keeps its buttons and ignores hover | `tests/card-view.sh` | pre-merge |
| O7 names are set | `tests/card-view.sh`, and `tests/ui-menu.cjs` for the reply | pre-merge |
| O8 names reach the desktop's accessibility tree | a check of the live menu after the pin update | post-merge |

## Steps

1. `HerdrStore.qml:571-607`, `HerdrModel.qml:657-667, 849-885`, `Card.qml:259-310, 795-815`:
   empty text, host lines and wrapping (O1, O2, O5).
   - `listed`, `appListed` and `herdrMissing` in the store, forwarded by the model.
   - `emptyText()`, `hostLines()` (`{text, bad}` per line) and `hostWord(host)`:
     running, nothing running, checking, not installed, or the reason.
   - `hostBox` in the card between the rule and `staleBox`, counted in `chrome`.
   - `titleText()` without the marks, `errorLine()` without the host reasons.
   - The error and config lines wrap to three lines in both surfaces.
   - Node cases for every line of the table above in both surfaces, and for: demo
     mode after a missing answer, a host that answers `missing`, a menu closed and
     opened again, a failed local list beside a good host, and ten failed hosts.

   → verify by `node tests/ui-model.cjs`, `node tests/session-actions.cjs` and
   `node tests/ui-card.cjs`
   Deps: none
   Traps: `chrome` must count every visible part, or the list overflows the card;
   the #42 cases that expect host reasons in `errorLine()` move to `hostLines()`
   Skills: none
2. `Card.qml:312-335`, `HerdrModel.qml:279-334`: the list keeps its place (O4).
   - `ScriptModel` with `objectProp: "rowId"`; `rebuild()` copies each row with
     its `rowId` and drops a second row with the same one.
   - `cursorPlaced` only when there are rows.
   - New `tests/card-view.sh` and `.qml`: the real `Card.qml` in the installed
     shell's modules, headless, with its own `HOME`, a fake `herdr-sessions` and a
     fake `hc`. It never reads the real host file or starts the real `hc`.
     - same order, new data: the scroll position and the row under it stay
     - one sequence with an agent that is selected, explained and blinking: a poll
       with new objects; its session moves and its agents change order; its pane
       goes away. After each, the cursor, the explanation, the blinking and the
       hovered row belong to the right pane, or are gone with it
     - a selected row that moves out of view is scrolled to
   - Node: two rows with the same key and different data, where the first one goes
     away between the question and the answer. The recorded command is for the row
     that was asked about, or nothing runs.

   → verify by `bash tests/card-view.sh` and `node tests/session-actions.cjs`
   Deps: 1
   Traps: `showRow` uses `itemAtIndex`, so the index must still match `sessions`;
   `modelData` changes under a living delegate, so nothing may read it only once;
   a remote row keeps its empty `kind` (#41)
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
   - `handleKey`: Esc cancels; Left, Right, Tab, Backtab, h and l switch; Return and
     Enter answer; Up, Down, Page Up and Page Down scroll. Any other key does nothing.
   - Hovering highlights and never changes `selectedIndex`.
   - Cases in `tests/card-view.sh`:
     - 500 names in a small card: both buttons inside it, the last name can be
       reached, and the font is larger at 1.6 than at 0.8
     - each key, and scrolling never changes the selection
     - the pointer rests on Confirm while the dialog opens, twice: Return cancels
     - a click outside cancels and does not reach the row below
     - Confirm sends exactly one answer
   - The "agent is busy, send anyway?" question in the menu uses the same dialog:
     `tests/legacy-menu.cjs` checks that it still opens on Cancel.

   → verify by `bash tests/card-view.sh`, `bash tests/qml-load.sh`,
   `node tests/session-actions.cjs` and `node tests/legacy-menu.cjs`
   Deps: 2
   Traps: this stands in front of kill and delete, so a click outside must cancel
   and nothing may confirm by default; the text stays plain, never markup
   Skills: none
5. `Card.qml`, `Menu.qml:520-548`, `ConfirmOverlay.qml`: names (O7).
   - Error line as an alert; host lines, empty text and reply as text; the dialog
     with its message; its buttons as buttons.
   - A session row also says "2 needs you" or "stopped".
   - The marks are not read out, because the word is already in the row's name.

   → verify by `bash tests/card-view.sh` and `node tests/ui-menu.cjs`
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
   real bar, and read the accessibility tree, the reply included (O8).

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

- O1: the cases for each empty text are in `tests/session-actions.cjs`, which
  already has the store's state, not in `tests/ui-model.cjs`.

## Evidence

- 1 red: `node tests/session-actions.cjs` → "Missing function: hostWord"; `node tests/ui-card.cjs` → AssertionError
- 1: all eight `tests/*.cjs`, `bash tests/shared-store.sh` and `bash tests/qml-load.sh` → exit 0
- 2 red: `bash tests/card-view.sh` with the old list → "the scroll position after a poll: got 0, want 300"
- 2: `bash tests/card-view.sh`, three times → exit 0 each; `node tests/session-actions.cjs` → exit 0
- 3 red: `node tests/ui-model.cjs` → "Missing function: statusMark"; `node tests/ui-panel.cjs` → "needs you: square"
- 3: `node tests/ui-model.cjs`, `node tests/ui-panel.cjs`, `node tests/ui-contrast.cjs` and `bash tests/card-view.sh` → exit 0
- 3: `bash tests/card-view.sh <directory>` → four screenshots, dark and light at 0.8 and 1.6, looked at by the manager: marks clear, titles in line
- 4 red: `bash tests/card-view.sh` with the shell's dialog → "both buttons are in the card: got false, want true"
- 4: `bash tests/card-view.sh` (case dialog), `node tests/legacy-menu.cjs`, `node tests/ui-menu.cjs` and `bash tests/qml-load.sh` → exit 0
- 4: `bash tests/card-view.sh <directory>` → the dialog's screenshot looked at by the manager: it scrolls, the buttons stay, Cancel is selected
- 5 red: `bash tests/card-view.sh` → "nothing visible is named: Looking for sessions…"; `node tests/ui-menu.cjs` → "the reply is named (#43)"
- 5: `bash tests/card-view.sh` (case names), `node tests/ui-menu.cjs` and `bash tests/qml-load.sh` → exit 0
- 6: `bash tests/herdr-sessions.sh` (375 cases), all eight `tests/*.cjs` and all seven other `tests/*.sh` → exit 0, no FAIL
- O1: `node tests/session-actions.cjs` → exit 0
- O2: `node tests/session-actions.cjs` → exit 0
- O3: `node tests/ui-model.cjs` and `node tests/ui-panel.cjs` → exit 0
- O4: `bash tests/card-view.sh` (cases list, follow) → exit 0
- O5: `node tests/ui-card.cjs` → exit 0
- O6: `bash tests/card-view.sh` (case dialog) → exit 0
- O7: `bash tests/card-view.sh` (case names) and `node tests/ui-menu.cjs` → exit 0
- 4 red: `bash tests/card-view.sh` (after the diff review) → "smallest pin at 0.8: both buttons are in the card: got false, want true"
- 6: every suite again after the review's fixes → exit 0, 375 script cases ok, shellcheck clean

## Review triage

Codex (model not reported) reviewed the first draft on 2026-12-30: NOT READY. The
manager confirmed each finding in the code and in the installed shell's dialog.
The scroll measurement, which Codex could not repeat, is the manager's own.

- codex r1: 6 findings
- codex r1 F1 hovering selects Kill in the shell's dialog, and copying that keeps the risk => fixed (plan/2026-12-30-43-visuals-accessibility.md)
- codex r1 F2 two rows with the same key have no defined outcome => fixed (plan/2026-12-30-43-visuals-accessibility.md)
- codex r1 F3 the empty text is wrong for hc-only machines, the panel and some host cases => fixed (plan/2026-12-30-43-visuals-accessibility.md)
- codex r1 F4 no test follows the cursor, explanation, blinking and hover through a poll => fixed (plan/2026-12-30-43-visuals-accessibility.md)
- codex r1 F5 many failed hosts push the sessions and the footer out of the menu => fixed (plan/2026-12-30-43-visuals-accessibility.md)
- codex r1 F6 the headless test cannot see the reply or the badge, and must not read the real setup => fixed (plan/2026-12-30-43-visuals-accessibility.md)

Codex (model not reported) reviewed the diff on 2026-12-30: NOT READY. The manager
confirmed all six in the code; the first two failed in a new test before the fix.
The fixes were not reviewed again.

- codex-diff r1: 6 findings
- codex-diff r1 F1 [blocker] on a small pinned card at a large text size the question has no height while Kill still works => fixed (8c6318c)
- codex-diff r1 F2 a narrowed pin at 1.6 pushes Cancel off the left edge => fixed (8c6318c)
- codex-diff r1 F3 the empty text names every host it waits for, without a limit => fixed (8c6318c)
- codex-diff r1 F4 the click-through test looks at a property that does not exist => fixed (8c6318c)
- codex-diff r1 F5 no test moves or removes the row under a resting pointer => fixed (8c6318c)
- codex-diff r1 F6 the scroll test never compares the row's position => fixed (8c6318c)
