---
status: approved
issue: 29
intent: intent/2026-12-10-29-pin-key-focus.md
---

# Spec: a card pinned with `p` takes the keyboard

## Design

Two blind fixes have failed, so the design comes in two parts. First a
diagnosis that tells three possible causes apart. Then the one fix that the
finding selects, or the approved fallback hint.

### What happens today (`Panel.qml`)

1. `p` in the dropdown calls `togglePin(true)` (`Card.qml:118`). That sets
   `pinFromKey` and writes `pinned: true` to the settings (`Panel.qml:137`).
2. `pinned` closes the dropdown, because `KeyboardPanel.open` is
   `opened && !pinned` (line 289). The dropdown holds the keyboard as a shell
   `KeyboardPanel`. At the same time the pin window (`PanelWindow`, layer Top,
   full screen with a `mask`) becomes visible.
3. The pin window maps with `keyboardFocus: None` (`focusArmed` is false at map
   time). `onVisibleChanged` (line 460) then sets `focusArmed = true`, which
   switches the window to `OnDemand`, and calls `pinCard.forceActiveFocus()`.

### Part 1: diagnosis (microVM, temporary logging, not committed)

In a disposable `nixarchy-desktop` VM, with the branch plugin and temporary
`console.log` lines, record one timeline per `p` press:

- the dropdown's visibility;
- the pin window's `visible`;
- `focusArmed`;
- the window's `active` (Qt's focus-in from the compositor);
- `activeFocusItem`.

Alongside it, record the compositor's view: `hyprctl -j layers` (keyboard
interactivity) and `hyprctl activewindow`. Then press arrows and check whether
the cursor moves.

The timeline tells three causes apart:

| | What the log shows | Cause |
| --- | --- | --- |
| H1 | The pin window never becomes `active` | Hyprland never gives keyboard focus to a layer surface that switches from None to OnDemand after it has mapped. It focuses OnDemand only at map time, and #23's map-as-OnDemand attempt raced the dropdown. |
| H2 | It becomes `active`, then loses it within milliseconds as the dropdown unmaps | Hyprland hands focus back to the previous client when the exclusive dropdown goes away. |
| H3 | `active` stays true, but `activeFocusItem` is not the card's key catcher | Qt focus is set before the window is active, or on the wrong item. |

### Part 2: the fix the finding selects

- **H3:** call `forceActiveFocus()` on the card's key catcher from the pin
  window's `onActiveChanged` (when it becomes true) instead of
  `Qt.callLater`. This is the smallest change.
- **H2 or H1:** order the hand-over. On a key pin, the pin window waits to map
  until the dropdown's surface is gone (`KeyboardPanel` reports closed). It then
  maps already `OnDemand`. That is the one moment Hyprland focuses an OnDemand
  surface, as the comment at line 329 says, and with nothing exclusive left to
  give focus back to. A mouse pin and a restored pin keep today's
  None→OnDemand arming after 300 ms, so neither steals focus.
- **If neither works in the VM:** use the approved fallback from intent Q1. After
  a key pin only, the card shows one muted line, "Click to use keys", until it
  gets focus or 5 s pass. #29 stays open with the recorded timeline. No
  `Exclusive` grab is added.

Whatever ships, the mouse pin, the restore at login and shell restart, and
click-away stay as they are. Those are the reasons for today's arming.

## Alternatives rejected

- **Exclusive focus on the pinned card**, permanent or as #23's 400 ms grab. The
  intent forbids it, and #23 showed that the short grab did not fix this.
- **Keep the dropdown open until the pin window has focus, then close it.**
  Two copies of the card would be on screen walking one cursor, which
  `Panel.qml:278` rules out by design.
- **Ask Hyprland through `hyprctl dispatch`.** There is no dispatcher that
  focuses a layer surface, and a plugin should not shell out to the compositor
  for focus.

## Risks

- **A focus steal at login or shell restart** if the key-pin path leaks into the
  restore path. `pinFromKey` is consumed once and is set only by `togglePin(true)`.
  The VM checks cover restart and mouse pin.
- **Behaviour may differ on the host's Hyprland version.** The VM template uses
  the same nixarchy Hyprland as p620 and razer. The owner confirms on p620 after
  deploy.
- **A delayed map** (H1/H2 path) could show a frame with no card between the
  dropdown closing and the pin appearing. This is checked by eye in the VM; the
  delay is one surface unmap.

## Verification

- **Diagnosis:** the timeline for at least three key pins, recorded in the plan.
  The cause is named before any fix is written.
- **microVM, after the fix:**
  - `p`, then Down/Up/Enter, works with no click: the screenshot shows the moved
    cursor.
  - A mouse pin does not take the keyboard until clicked.
  - `omarchy-restart-shell` with a pinned card does not take the keyboard from a
    focused terminal: typing in the terminal still lands there.
  - Clicking another window takes the keyboard away.
- **Tests:** a `tests/ui-*.cjs` source check for the selected wiring (for
  example, the key-pin path maps `OnDemand` only after the dropdown has closed).
  `tests/qml-load.sh` passes. The full suite and CI are green.
