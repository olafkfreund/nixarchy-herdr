---
status: approved
issue: 41
intent: intent/2026-12-30-41-safety-races.md
---

# Spec: safety and race fixes from the December review

Built on top of #42, which changes some of the same lines and merges first.

## Design

### O1: a remote row is always a herdr session

A row's `kind` decides whether a key talks to a herdr session on that host or to
a desktop-app agent through this machine's `hc`. A host's own list must not
choose that.

- `cmd_list_remote` drops `kind` from every row before it tags the row with the
  host. This is the trust boundary.
- `applyHostPayload` in `HerdrStore.qml` does the same and sets `host` to the
  host it polled, so the rule holds even if the script changes.
- Desktop-app rows for other machines still come only from this machine's own
  `app-list --remote`. They do not pass through either place.

### O2: a pane id starts with a letter, a digit or an underscore

`valid_pane_id` in the script and `validPane` in `HerdrModel.qml` require it for
the part before the colon. The part after it cannot be read as an option.
herdr's own ids (`w1:p2`) are not affected.

### O3: an exit that arrives first is not a failed start

`HerdrStore.startFailed` returns when the exit has already been stored, as
`HerdrActions.startFailed` does. The run then completes when its output arrives.

### O4: no dialog on a closed surface

In `HerdrModel.onResult`, a kill reply that says the sub-agents changed reopens
the dialog only while `opened` is true. A pinned panel also counts as opened.

If the surface is closed, the model keeps one notice, "the agents to end
changed; press the key again", and shows it in the error line the next time that
surface opens. Opening then clears it. A menu that was unloaded meanwhile already
says the same through `claimActions`, and both use one shared text.

### O5: a prompt really ends

Every `timeout` in `cmd_prompt` gets `-k 5`: it sends TERM at the limit and KILL
five seconds later.

| Where | Now | New |
|---|---|---|
| Local prompt | `timeout 300` | `timeout -k 5 300` |
| Prompt on the remote host | `timeout 300` | `timeout -k 5 300` |
| ssh around it | `timeout 305` | `timeout -k 5 310` |

- ssh waits longer than the remote side needs, so the remote result still wins.
- Exit 137 already counts as a timeout (`timed_out`).
- `Esc` sends TERM to `timeout`. With `-k`, GNU `timeout` then also sends KILL
  after five seconds. Checked with coreutils 9.12: a process that ignores TERM
  was gone one second after TERM with `-k 1`.

### O6: nobody is ended unseen

Listing every descendant of every agent on each poll is too expensive. For a
chain of 500 agents it took 4 seconds and made 11 MB, over the script's 8 MB
limit. So the full list is made only when it matters:

- The normal list keeps its 16-level limit.
- `app-kill` works out the complete list for the one agent being ended: every
  live descendant that ends with it, each once, at any depth. A visited set ends
  a loop, and the agent itself is never listed.
- If that differs from what the dialog showed, nothing is ended. The dialog opens
  again with the complete list. This is the existing "changed" path.

So for a tree deeper than 16 levels the dialog asks twice, and the second time
names everyone. Nothing can be ended before the complete list was shown.

The key that carries the list back is limited to 64 KB. A longer list is refused
with "too many agents to end at once", and nothing is ended.

## Alternatives rejected

- **Give app rows a different field name instead of dropping `kind`:** it touches
  every surface and protects no better.
- **Refuse a host's whole answer when a row has a `kind`:** one odd row would hide
  good sessions.
- **Raise the 16-level limit for the normal list:** too slow and too large, as
  measured above.
- **Ask `hc` for the complete list when `K` is pressed:** a delay before every
  dialog, for a case that is rare.
- **Pass pane ids after `--`:** herdr's `agent focus` takes no `--`, as noted in
  `cmd_focus`.

## Risks

- **A dialog that asks twice** may surprise someone with a very deep tree. The
  second one shows the longer list.
- **A lost connection during a remote prompt** still ends the prompt there, now
  within about five seconds even if it ignores TERM.
- **#42 touches the same lines** in `cmd_list_remote` and `applyHostPayload`.
  This branch is rebased on it before any code is written.

## Verification

Fakes only. Each new case is run first without its fix and must fail.

- O1: the fake ssh returns a row with `kind: "app"` and pane `t1`. The script's
  output has no `kind`. In the node tests, `i`, `K` and Enter on that row start
  no `app-*` command. Rows from `app-list --remote` keep working.
- O2: `-h:1` and `-x:p1` are refused by the script for focus, explain and prompt,
  with nothing called, and by `validPane`. `w1:p2` and `_a:1` are accepted.
- O3: in the node tests, exit, then `running` false, then output gives one good
  result. A run that never started still fails once.
- O4: a changed reply while closed opens no dialog. Opening shows the notice once.
  The same reply while open or pinned opens the dialog, as now.
- O5: a fake herdr that ignores TERM, with the limit shortened for the test, is
  gone within the extra time. Checked locally, through the fake ssh, and after a
  cancel.
- O6: for a chain with 20 descendants, `app-kill` with the 16 the list showed is
  refused, names all 20, and works with the returned key. A loop finishes in
  under 2 seconds. The existing 500-agent case stays under 5 seconds.
