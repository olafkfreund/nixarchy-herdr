---
status: approved
issue: 39
author: olafkfreund
---

# Intent: show why a classic herdr agent needs you

## Problem

A classic herdr agent that is blocked shows only "needs you" in the card and the
menu (`HerdrModel.qml:802`). Finding out *what* it needs means leaving the panel
and switching to its window: a permission prompt, a question, or a stuck screen
look the same from the bar.

App agents (herdr-core) do better. They already say "needs you: permission",
"question" or "auth", because hc's OSC 7501 report carries a kind.

herdr 0.9.5 has `herdr agent explain <pane>`. It is read-only and names:

- the agent;
- the state herdr detected;
- the detection rule that matched;
- the screen text it matched on.

For example, an idle Claude pane on p620 today:

```text
agent: claude
state: idle
rule: live_prompt_box (region=prompt_box_body priority=950)
evidence: "❯\n"
```

For a blocked agent, the evidence is the question or prompt it is waiting on.
The plugin never calls it. It uses only `session list`, `api snapshot`,
`agent focus`, `agent prompt` and the session stop and delete commands.

## Proposed outcome

- **See what a blocked agent is waiting on.** On a blocked classic agent row,
  you can see the question or prompt it is waiting on without leaving the
  panel. The same works in the menu, and for agents on other hosts in the menu.
- **No cost when you don't look.** The bar's badge and poll cost nothing extra:
  `explain` runs only when you ask for it.
- **Bad output is safe.** An agent the explanation cannot read, or a herdr
  without `explain`, shows a short reason. It never shows an empty or broken
  line.
- **App agents keep what they show today.**

## Affected users and systems

- `bin/herdr-sessions`: a new read-only subcommand, local and over ssh like
  `focus`.
- `HerdrModel.qml`, `Card.qml` and `Menu.qml`: where and how the explanation is
  shown.
- The tests: `tests/herdr-sessions.sh` with the fake herdr, and the node UI
  suites.
- README key list; `bin/herdr-menu-keys` if a key is added.

## Constraints

- **Read-only.** No call that changes an agent or a session.
- **Treated as untrusted.**
  - The evidence is screen text from the agent's terminal: show it as plain
    text, never as markup.
  - Bound it in length, as the reply excerpt is.
  - Never pass it back into a command.
- **Remote calls time out.** Remote hosts use the same ssh path and timeout as
  today's remote actions, so an unreachable host cannot hang the panel.
- **Demo mode.** It answers from canned data and runs nothing.
- **Version support.** Works with the herdr version installed now (0.9.5). If an
  older herdr lacks `explain`, the plugin says so instead of failing.

## Open questions

Answered at approval (2026-12-10): the proposed answers below were accepted.

1. **How to ask.** Options:
   - a key on the agent row;
   - the explanation shown inline under the row when the cursor is on a blocked
     agent;
   - both.

   Proposed: a key, `w` for "why". It toggles a short block under the row, so
   nothing runs until asked. The spec checks that `w` is free.
2. **Which agents.** Options:
   - only blocked agents;
   - any classic agent, so an idle or unknown state can be checked too.

   Proposed: any classic agent, since detection is what it explains. Blocked is
   the case the feature exists for.
3. **Scope of herdr 0.9 features.** `herdr worktree` (a new session as a git
   worktree) and `agent wait` are separate features. Proposed: leave them for
   their own issues.
