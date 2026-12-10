---
status: draft
issue: 29
spec: spec/2026-12-10-29-pin-key-focus.md
tiers:
  1: standard  # diagnosis in a microVM with temporary logging; nothing committed except the recorded timeline
  2: standard  # focus wiring in Panel.qml with a node source/logic check in tests/ui-panel.cjs
  3: standard  # live checks of the fix and of the no-focus-steal paths in the microVM
  4: light     # README line if behaviour is user-visible, manifest version
reviewers:
  - codex  # plan reviewer and diff reviewer under the team policy (Claude implements, so Codex reviews the diff)
---

# Plan: a card pinned with `p` takes the keyboard

All steps are sequential (each depends on the last finding), so the manager does
them; no `coders:`.

## Approved decisions (from the spec)

- Diagnose first, in a disposable microVM, and tell three causes apart:
  - **H1:** the compositor never focuses the pin surface;
  - **H2:** it does, then loses focus as the dropdown unmaps;
  - **H3:** the window is active but Qt's focus item is wrong.

  The cause is named before any fix is written.
- The fix follows the finding:
  - **H3:** focus the key catcher from `onActiveChanged`;
  - **H1/H2:** map the key-pinned window so that it takes focus at map time,
    with nothing exclusive left to hand focus back;
  - **otherwise:** the approved fallback, a muted "Click to use keys" line for up
    to 5 s after a key pin only, with #29 left open.
- These stay as they are: mouse pin, restore at login or shell restart, and
  click-away. No permanent `Exclusive` grab.
- Rejected:
  - a permanent or 400 ms Exclusive grab after the window has mapped (#23 tried
    it);
  - keeping the dropdown open until the pin has focus (two cards would walk one
    cursor);
  - a `hyprctl` dispatch (no dispatcher focuses a layer surface).

## What the shell already knows (read 2026-12-10)

`omarchy-edge` `share/omarchy/shell/Ui/KeyboardPanel.qml` (the dropdown) says:

- lines 150–160: "Hyprland focuses OnDemand when a surface first maps, but not
  when an already-mapped … surface changes from None back to OnDemand";
- line 157: so it maps with a brief `Exclusive` *prime*, bound before the map;
- lines 133 and 161: it settles on `OnDemand` 75 ms after
  `backingWindowVisible`, then calls `focusTarget.forceActiveFocus()` through
  `Qt.callLater`.

Our pin window does the opposite: it maps as `None` and flips to `OnDemand`
afterwards (`Panel.qml:336` and line 460). That matches H1 exactly, so H1 is the
expected finding. #23's attempts changed the focus mode only after the map,
which would explain why both failed. Step 1 still has to prove this.

## Steps

1. **Diagnosis (microVM, nothing committed).**
   - Create a `nixarchy-desktop` VM with this repo shared at `/work`, and copy the
     plugin to `~/.config/omarchy/plugins/nixarchy.herdr`. Use an hc-only setup
     with demo mode on, so rows exist without real sessions (needs #31 merged
     first, or run `demo on` with a herdr shim).
   - Add temporary `console.log("PIN29", …)` lines to the pin window's
     `onVisibleChanged`, `onBackingWindowVisibleChanged`, `onFocusArmedChanged`
     and `Window.onActiveChanged`, and to the dropdown `KeyboardPanel`'s
     `onOpenChanged` and `onVisibleChanged`. Log `Date.now()`, the window's
     `active`, `Window.activeFocusItem`, and the current `keyboardFocus`.
   - Restart the shell. Open the dropdown by clicking the bar button with
     `ydotool`, as in #23. Press `p` with `wtype`, then Down three times.
   - Each time, record `hyprctl -j layers` (namespace `omarchy-herdr-pin`,
     `keyboardInteractive`) and `hyprctl activewindow`.
   - Do 3 runs. Read the log from the shell's `log.qslog` (`qs log`).
   - Write the timeline and the named cause (H1/H2/H3) into this plan under
     **Implementation notes**.

   → verify: the cause is named in the plan, backed by the log lines.

   Traps:
   - The guest's Hyprland uses the Lua dispatch syntax, so `hyprctl dispatch exec`
     fails. Launch programs with `setsid -f` and the Wayland env instead.
   - `grim` can hang. Use `timeout 20 grim`.
   - Use `omarchy-restart-shell`, not `reloadPlugins`: `reloadPlugins` keeps the
     old QML types.
   - Never run this on the host's own shell.

2. **Fix in `Panel.qml`** (the expected H1/H2 version; adapt it to the step 1
   finding and record any deviation here):
   - New property on `pinWindow`: `property bool keyPrime: false`.
   - `togglePin(true)` (line 137) already sets `root.pinFromKey`. The pin window
     binds `keyPrime` *before* it becomes visible: in `togglePin`, when `fromKey`
     and not yet pinned, set `pinWindow.keyPrime = true` before
     `persistSettings`.
   - `WlrLayershell.keyboardFocus` (line 336):
     `keyPrime ? WlrKeyboardFocus.Exclusive : (focusArmed ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None)`.
   - `onBackingWindowVisibleChanged`: if visible and `keyPrime`, start a 75 ms
     `primeTimer`. When it fires: `keyPrime = false; focusArmed = true`, then
     `Qt.callLater(function () { pinCard.forceActiveFocus() })`.
   - `onVisibleChanged`: the key-pin branch no longer sets `focusArmed` itself
     (the prime does). The mouse and restore branch keeps `armTimer` (300 ms,
     None→OnDemand, no map focus). When the window hides, reset `keyPrime` and
     stop `primeTimer`.
   - For H3 only: instead of the above, focus `pinCard` in `Window.onActiveChanged`
     when it becomes active and `pinFromKey` was consumed.
   - For the fallback: a `Text` in `Card.qml`, after the header, "Click to use
     keys", in the muted colour (alpha). It shows when `panel.keyPinHint` is true;
     the model sets that on a key pin and clears it on focus or after 5 s.
   - **`tests/ui-panel.cjs`**: extend the existing `togglePin` and `onVisibleChanged`
     cases (lines 38–60):
     - a key pin sets `keyPrime` before persist;
     - a mouse pin never sets it;
     - the prime timer settles to armed and focuses;
     - hiding clears `keyPrime`.

     Add a source check that `keyboardFocus` binds `Exclusive` only through
     `keyPrime`.

   → verify: `node tests/ui-panel.cjs` and the full node suite;
   `bash tests/qml-load.sh`.

   Traps:
   - `backingWindowVisible` is the Quickshell `PanelWindow` property that the
     shell's own panel uses; confirm it compiles with `qml-load.sh`.
   - The Exclusive phase must end even if the timer never fires (for example, the
     window hides in between): the hide path clears `keyPrime`.

3. **Live checks (microVM)**, the spec's verification list, each with a
   screenshot or a log line:
   - `p`, then Down×2 and Enter, works with no click: the cursor moves;
   - a mouse pin does not take keys until clicked;
   - `omarchy-restart-shell` with a pinned card: text typed into a focused `foot`
     still lands in `foot`;
   - clicking another window takes the keys away;
   - no frame without a card between the dropdown closing and the pin appearing
     (check by eye on the screenshots).

   Record the results here. Stop and remove the VM.

   → verify: every item above is recorded with its evidence.

4. **`manifest.json`** version `1.4.2`. **README:** no change if the fix works,
   since pinning with `p` is already documented as keyboard-usable. If the
   fallback ships, add one line about the hint.

   → verify: `jq -e '.version == "1.4.2"' manifest.json`, then the full suite:

   ```bash
   for f in tests/*.cjs; do node "$f" || exit 1; done
   bash tests/herdr-sessions.sh
   shellcheck bin/herdr-sessions bin/herdr-menu-keys
   bash tests/qml-load.sh
   ```

## Tests

- `tests/ui-panel.cjs`: the new key-prime cases.
- The full node suite, `tests/herdr-sessions.sh`, shellcheck and
  `tests/qml-load.sh` pass. CI is green.
- The microVM checks in step 3.

## Rollback

Revert the PR. The pin window goes back to None→OnDemand arming, which is
today's behaviour (a click is needed after `p`).

## Review triage
