---
status: approved
issue: 29
author: olafkfreund
---

# Intent: a card pinned with `p` takes the keyboard

## Problem

In the bar dropdown, `p` pins the card to the desktop. The pinned card then does
not get the keyboard: arrows, Enter and the other keys do nothing until you click
the card. So a keyboard user who pins the card has to reach for the mouse at once,
which defeats the point of pinning from the keyboard. Plugin 1.1.0 behaves the
same, so this is not a recent regression (found in the #23 microVM checks).

Two fixes were tried in #23 and reverted:

- mapping the pin window with `OnDemand` focus when pinned by key;
- a 400 ms `Exclusive` grab after a key pin.

The likely cause is timing. The dropdown holds the keyboard exclusively and
closes in the same moment the pin window maps, so Hyprland gives focus back to
the previous window and not to the new card. This has not been proven. The
`togglePin(fromKey)` wiring from #23 (`Panel.qml:137`, `pinFromKey`) is already
in place for a fix.

## Proposed outcome

- After `p` in the dropdown, the pinned card has the keyboard straight away: the
  arrows move the cursor and Enter acts, with no click.
- Everything else stays as it is today:
  - a card pinned with the mouse is focused by a click;
  - after a shell restart or login, the pinned card does not take the keyboard
    from whatever you were typing in;
  - clicking another window takes the keyboard away from the card as usual.

## Affected users and systems

- `Panel.qml` (pin window, focus arming); maybe `Card.qml` key handling.
- Hyprland layer-shell focus on p620 and razer. Tests run in a disposable
  desktop microVM first.

## Constraints

- No permanent `Exclusive` grab on the pinned card: it is a panel you leave
  lying about, and it must not hold the keyboard hostage.
- No focus steal on a shell restart or a mouse pin. This is the reason for the
  current None→OnDemand arming, so that behaviour must survive.
- The cause is found and shown in the microVM before any fix is chosen. Two blind
  attempts have already failed.

## Open questions

1. **Answered (owner approval, 2026-12-10): the proposed hint.** If Hyprland gives no reliable way for a layer surface to take focus as the
   dropdown closes, what is acceptable instead? Proposed: one short hint on the
   card after a key pin ("click to use keys"), and the issue stays open with the
   finding. The alternative is to close it as an upstream limitation with no
   change.
