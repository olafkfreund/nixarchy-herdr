---
status: approved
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
  - **H1/H2:** a key pin waits until the dropdown's surface has unmapped, then
    maps already `OnDemand` (no `Exclusive`);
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

`omarchy-edge` `share/omarchy/shell/Ui/KeyboardPanel.qml` (the dropdown):

- lines 150–160: "Hyprland focuses OnDemand when a surface first maps, but not
  when an already-mapped … surface changes from None back to OnDemand".
- line 140: the dropdown stays **mapped during its fade-out** after `open`
  becomes false (`visible: open || card.opacity > 0 || …`), and its keyboard mode
  drops to `None` at once (line 157).
- lines 300–309: on open it queues `focusTarget.forceActiveFocus()` through
  `Qt.callLater`. The 75 ms timer at lines 330–337 only settles
  `Exclusive` → `OnDemand`.

Our pin window does the opposite: it maps as `None` and flips to `OnDemand`
afterwards (`Panel.qml:336` and line 460). That is consistent with H1, but the
first Wayland commit's mode is **unverified** until step 1 shows it.

Note: `pinWindow.active` (`Panel.qml:352`) means `pinCard.activeFocus`, not
window activation. The diagnosis must not use it.

## Steps

1. **Diagnosis (microVM, nothing committed).**
   - Create a `nixarchy-desktop` VM with this repo shared at `/work`, and copy the
     plugin to `~/.config/omarchy/plugins/nixarchy.herdr`. Turn demo mode on, so
     rows exist without real sessions (needs #31 merged first, or a `herdr`
     shim).
   - Confirm that the plugin **loads live**: the bar button shows, and the log
     has no `KeyboardPanel unavailable`. `tests/qml-load.sh` accepts that error
     for `Panel.qml`, so it proves nothing here.
   - Add temporary `console.log("PIN29", Date.now(), …)` lines. One item inside
     each surface (the dropdown's `Card`, and `pinCard`) logs, on every change:
     - `Window.active` (Qt window activation, read through the attached `Window`
       property of an item in that surface);
     - `Window.activeFocusItem`, and whether it is `pinCard` or the dropdown's
       focus target.

     The pin window also logs `visible`, `backingWindowVisible` and
     `WlrLayershell.keyboardFocus`. The dropdown logs `open`, `visible`,
     `backingWindowVisible` and its `keyboardFocus`.
   - Restart the shell. Open the dropdown by clicking the bar button with
     `ydotool`. Press `p` with `wtype`, then Down three times. Also record
     `hyprctl -j layers` (namespace `omarchy-herdr-pin`) and
     `hyprctl activewindow` at each step.
   - Do 3 runs. Read the log from the shell's `log.qslog` (`qs log`).
   - Name the cause **only from a causal sequence**:
     - **H1:** the pin window's `Window.active` never becomes true;
     - **H2:** it becomes true, then false at the same moment the dropdown's
       backing window unmaps;
     - **H3:** `Window.active` stays true, but `activeFocusItem` is not `pinCard`.

     A timeline that shows only correlation leaves the cause unresolved. Record
     that, and go to the fallback.
   - Write the timeline and the finding into this plan under **Implementation
     notes**.

   → verify: the cause (or "unresolved") is in the plan, with the log lines.

   Traps:
   - The guest's Hyprland uses the Lua dispatch syntax. Launch programs with
     `setsid -f` and the Wayland env.
   - Use `timeout 20 grim`.
   - Use `omarchy-restart-shell`, not `reloadPlugins`.
   - Never run this on the host's own shell.

2. **Fix, by finding.** All branches share one **one-shot key-pin request**
   on `root` (Panel), `keyPinRequest`:
   - set by `togglePin(true)` when pinning;
   - cleared when it has been served, and by `togglePin(false)` (a mouse pin or an
     unpin), by the pin window hiding, and by a 2 s safety `Timer`.

   It replaces the consumed-on-visible `pinFromKey` (`Panel.qml:467`), so a
   cancelled key pin cannot leak into a later mouse pin or restore.

   - **H1 or H2 (the spec's design): map after the dropdown has gone, already
     OnDemand.**
     - `pinWindow.visible` (line 322) becomes
       `root.pinned && root.opened && !(root.keyPinRequest && panel.visible)`.
       A key pin waits until the dropdown's surface has unmapped, after its
       fade-out.
     - `WlrLayershell.keyboardFocus` (line 336) becomes
       `(root.keyPinRequest || focusArmed) ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None`.
       It is OnDemand at the first commit only for a key pin.
     - The focus is served when the window's `Window.active` turns true
       (`onActiveChanged` on `pinCard`'s attached `Window`). It calls
       `pinCard.forceActiveFocus()`, sets `focusArmed = true`, and clears the
       request. Calling it on `backingWindowVisible` and on `visible` as well
       (whichever comes last) covers both orders of events.
     - The mouse and restore paths keep `armTimer` unchanged.
     - No `Exclusive` anywhere. If OnDemand at map does not focus even with the
       dropdown gone, **stop**: that contradicts the spec's design. Take it back
       to the owner, or use the fallback.
   - **H3: focus the right item when the window activates.**
     - Keep the map as it is today.
     - On the pin window's `Window.active` becoming true while `keyPinRequest`
       is set: `pinCard.forceActiveFocus()`, then clear the request.
   - **Fallback (cause unresolved, or no fix works).**
     - A per-surface `property bool keyHint` on `pinWindow`, not on the shared
       model, so the dropdown card never shows it. It is set when a key pin is
       served without focus.
     - It clears on `pinCard.activeFocus`, after 5 s (`Timer`), and on hide.
     - `Card.qml` shows a muted line, "Click to use keys", when its `hint`
       property (passed by the pin card only) is true.

   - **`tests/ui-panel.cjs`**, per the branch taken (extend the cases at lines
     38–60):
     - **Common:**
       - a key pin sets `keyPinRequest`, and a mouse pin does not;
       - `togglePin(false)` after a key pin that never showed clears it;
       - hiding clears it;
       - the 2 s safety timer clears it;
       - a restore (pinned at start) never sets it.
     - **H1/H2:**
       - `visible` stays false while `keyPinRequest && panel.visible`;
       - `keyboardFocus` is OnDemand only with the request or `focusArmed`;
       - `onActiveChanged` focuses and clears;
       - a source check that `Exclusive` does not appear in `Panel.qml`.
     - **H3:** activation while the request is set focuses `pinCard` once; it
       does not focus without the request.
     - **Fallback:**
       - the hint is set only on the pin card;
       - it clears on focus and on the 5 s timer;
       - unpin followed by a mouse pin does not bring it back.

   → verify: `node tests/ui-panel.cjs` and the full node suite;
   `bash tests/qml-load.sh`. The live load in step 3 is the real proof.

   Traps:
   - `panel` is the dropdown `KeyboardPanel` id (`Panel.qml:283`), and
     `panel.visible` covers its fade-out.
   - Hiding the pin window must clear the request; see the safety timer.

3. **Live checks (microVM)**, by branch:
   - **H1/H2/H3:**
     - `p`, then Down×2: a log line shows the cursor moving;
     - Enter: a temporary `PIN29 activate` log line in `activateCursor`
       (`HerdrModel.qml:673`) shows the row it activated. Demo `open` and
       `focus` do nothing, so a log line is the only proof.
   - **Fallback:** after `p`, the hint shows on the pinned card only; it goes
     after a click or within 5 s; unpinning and then a mouse pin show no hint.
   - **Always:**
     - a mouse pin does not take keys until clicked;
     - `omarchy-restart-shell` with a pinned card: text typed into a focused
       `foot` still lands in `foot`;
     - clicking another window takes the keys away.
   - **No blank frame** between the dropdown going and the pin appearing: record
     2 s with `wf-recorder`, extract the frames with `ffmpeg`, and check them.
   - Record the results here; stop and remove the VM.

   → verify: every item above is recorded with its evidence.

4. **`manifest.json`** version `1.4.2`. **README:** no change if a fix works. If
   the fallback ships, add one line about the hint.

   → verify: `jq -e '.version == "1.4.2"' manifest.json`, then the full suite:

   ```bash
   for f in tests/*.cjs; do node "$f" || exit 1; done
   bash tests/herdr-sessions.sh
   shellcheck bin/herdr-sessions bin/herdr-menu-keys
   bash tests/qml-load.sh
   ```

## Tests

- `tests/ui-panel.cjs`: the key-pin request cases and the cases for the branch taken.
- The full node suite, `tests/herdr-sessions.sh`, shellcheck and
  `tests/qml-load.sh` pass. CI is green.
- The microVM checks in step 3.

## Rollback

Revert the PR. The pin window goes back to None→OnDemand arming and `pinFromKey`, which is
today's behaviour (a click is needed after `p`).

## Implementation notes

### Step 1 diagnosis (2026-12-10, microVM `pin29-…`, `nixarchy-desktop`)

- **Setup:**
  - the branch plugin plus #31's `herdr-sessions`, with temporary `PIN29`
    logging;
  - demo mode on;
  - the live load checked: the bar button shows with its badge, and there is no
    `KeyboardPanel unavailable`;
  - omarchy-edge `20261130-745271c`.
- **Opening the dropdown:** two ways.
  - Keyboard summon: a temporary auto-open that calls the widget's `open()`, the
    same path as the shell's hotkey summon.
  - A real mouse click: `wlrctl pointer click` on the bar button. The guest has
    no `uinput`, so `ydotool` cannot run there.

  Then `wtype p` and three `Down`.
- **Result: not reproduced, 4 runs out of 4** (2 keyboard-opened,
  2 mouse-opened). Run 2 (mouse-opened), times in ms after `p`:

  ```text
  +0    pin.visible true, pinFromKey true
  +0    pin.focusArmed true (OnDemand), pin.backing true
  +2    drop.visible false (no fade-out held)
  +28   drop.backing false, drop.Window.active false, drop.open false
  +160  pin.activeFocusItem pinCard, pinCard.activeFocus true, pin.Window.active true
  +1633, +2182, +2710  model.moveCursor 2, 3, 4 (each Down moved the cursor)
  ```

  The other three runs show the same order, with focus 140–200 ms after `p`.
- **Reading:** none of H1/H2/H3 holds today. The pin window gets compositor and
  Qt focus once the dropdown has unmapped, and keys reach the card. The #23 key
  wiring (`pinFromKey` arms `OnDemand` at once) is what runs here. The likely
  cause of the #23 report is the shell's dropdown at the time. Today's
  `KeyboardPanel` drops its keyboard mode to `None` the moment `open` turns false,
  and it unmaps within ~30 ms. This is inferred, not proven, because the older
  shell was not re-run.
- **Consequence:** the plan's fix branches have nothing to fix in the VM.
  Steps 2–4 wait for the owner's decision; this is recorded as a deviation.

- **Outcome (2026-12-10):**
  - the owner approved continuing on the diagnosis;
  - #29 closes as not reproduced on omarchy-edge `20261130-745271c`;
  - steps 2–4 are not carried out, and no code changes;
  - this branch lands the intent, spec and plan, with the diagnosis, so the
    finding stays on record.

  If the bug returns on a real host, reopen #29 and resume at step 2 with the
  timeline above as the baseline.

## Review triage

- codex plan r1: 5 findings (model not reported; agent-mcp CLI run)
- codex plan r1 F1 [blocker] the fix drifted from the spec: an Exclusive prime instead of mapping after the dropdown unmaps => fixed: the H1/H2 branch maps after `panel.visible` is false, OnDemand at first commit, no `Exclusive`; it goes back to the owner if that fails
- codex plan r1 F2 [blocker] the diagnosis read `pinWindow.active`, which is `pinCard.activeFocus`, so it could not tell H3 from H1; it would also name H2 from correlation alone => fixed: Qt `Window.active` and `activeFocusItem` in both surfaces, with backing visibility and mode; the cause is named only from a causal sequence, else "unresolved"
- codex plan r1 F3 the prime could stick, and a cancelled key pin could leak into a later pin => fixed: a one-shot `keyPinRequest` cleared by serve, a mouse pin or unpin, hide and a 2 s safety timer; it replaces `pinFromKey`
- codex plan r1 F4 the tests assumed one branch; the fallback flag was model-wide and shared by both cards => fixed: tests per branch; `keyHint` lives on `pinWindow` only
- codex plan r1 F5 the evidence was weak: `qml-load` accepts `KeyboardPanel unavailable`, demo Enter does nothing, screenshots miss a blank frame => fixed: a live-load check, an `activateCursor` log line, and a `wf-recorder` frame check
- codex plan r1 claim: the shell focuses after its 75 ms timer => refuted by codex; accepted, plan text corrected (focus is queued on open)
