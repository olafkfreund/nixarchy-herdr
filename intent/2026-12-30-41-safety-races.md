---
status: approved
issue: 41
author: olafkfreund
---

# Intent: safety and race fixes from the December review

## Problem

The 2026-12-30 review (Codex and agy, checked against the code by Fable and
the manager) found places where the plugin trusts too much or reports the wrong
thing. None is known to have caused harm.

- **A remote host can pass its rows off as desktop-app rows.** The plugin keeps
  whatever row type a host sends. If a misbehaving host is also a connected hc
  machine, pressing `i` or `K` on its row can act on an agent on this machine
  (`bin/herdr-sessions:815`, `HerdrStore.qml:338`, `HerdrModel.qml:973`).
- **A pane id may start with `-`.** The check allows it, although the comment in
  `cmd_focus` says an id can never look like an option
  (`bin/herdr-sessions:135`, `HerdrModel.qml:201`).
- **A good poll can be reported as "could not start herdr-sessions".** That
  happens if the exit arrives before the output. `HerdrActions.qml:99` guards
  against it and `HerdrStore.qml:288` does not. The order has not been observed
  live.
- **The kill dialog can come back behind a closed panel.** If the sub-agents
  changed since the question was shown, the question is asked again even when
  the panel has closed (`HerdrModel.qml:223`).
- **A prompt can outlive its 5-minute limit.** The timeouts send only TERM, so
  a process that ignores it keeps running (`bin/herdr-sessions:1171-1178`).
- **The kill dialog can leave out sub-agents.** It stops at 16 levels
  (`bin/herdr-sessions:374`), while the approved spec for #22 says every
  sub-agent is named.

agy also suspected that a prompt starting with `-` is read as an option. That
is not so: herdr 0.9.5 accepts `-x` and `--help` as prompt text.

## Proposed outcome

- **O1.** Nothing a remote host sends can make a key act on an agent on this
  machine.
- **O2.** A pane id that starts with `-` is refused before any command runs.
- **O3.** A poll that succeeded is never shown as "could not start", whichever
  of its output and exit arrives first.
- **O4.** A confirm dialog never opens on a surface that is closed. The next
  time it opens, the surface says the agents changed.
- **O5.** A prompt ends within a few seconds of its time limit, locally and on
  a remote host, even when the process ignores TERM.
- **O6.** The kill dialog names every sub-agent at any depth. Bad data with a
  loop in it cannot hang the script.

## Affected users and systems

- `bin/herdr-sessions`, `HerdrStore.qml`, `HerdrModel.qml` and their tests.
- Users with remote hosts or desktop-app agents. Others see no change.

## Constraints

- No new features and no new keys.
- Real desktop-app agents on connected hc machines keep working as now.
- Cancelling a prompt with `Esc` still stops the wait, locally and remotely.
- Tests use fakes only: no real session, agent or host is touched.
- Each fix starts with a test that fails without it.

## Open questions

None. Whether output and exit really arrive in the wrong order does not change
the fix: the guard already used for actions covers both orders.
