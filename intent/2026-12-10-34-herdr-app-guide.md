---
status: approved
issue: 34
author: olafkfreund
---

# Intent: use the Herdr app the way its own guide says

## Problem

The Herdr app ships an agent guide (`defaults/AGENTS.md`, written to
`~/.config/herdr-app/AGENTS.md` on every start). The owner wants the plugin to
follow it and get more out of the app. A check on 2026-12-10 found that the
plugin uses only documented interfaces, but it misses three things the guide
describes:

1. **Sub-agents.** A terminal that an agent started with `hc run` shows as a row
   in the card and the menu. It has no pane of its own. The guide opens such a
   terminal with `terminal.peek`. The plugin sends `agent.focus --terminal`,
   which is meant for agents that have a pane. What that does for a paneless
   sub-agent today is not yet verified.
2. **Broken app config is invisible.** When a layout, `keys.json`,
   `settings.json` or mod is invalid, the app keeps the last good version,
   writes `<name>.error`, and lists the problem in `herdr-app status` `.errors`.
   Nothing on the desktop says so. An agent or a person who edited the app's
   files doesn't learn that the edit was rejected.
3. **Version drift.** The app is 0.1.18 here. 0.1.21 is out, and its guide
   differs by about 300 lines. nixos_config will bump it; the plugin parses
   `herdr-app ls`, `herdr-app status` and `hc ls --json`, and must keep working
   on both versions.

## Proposed outcome

- Enter on a sub-agent row shows that sub-agent in the app window, the same way
  the app's own Agents panel does. Enter on an agent with a pane is unchanged.
- When the app reports config errors, the plugin's card and menu show a short
  line saying which file is broken. The line goes away when the file is fixed.
  No new notification spam: it appears only while the menu or card is open, and
  as part of the bar tooltip.
- The plugin works with herdr-app 0.1.18 and 0.1.21, checked against both
  versions' output.

## Affected users and systems

- Plugin files: `bin/herdr-sessions` (app-focus, app-list), `HerdrModel.qml`,
  `Card.qml`, `Menu.qml`, tests, README.
- Hosts: p620 and razer (deploy as before, through nixarchy and nixos_config).
- Out of scope: the machine notes file `AGENTS.local.md` (nixos_config#3576,
  another session) and the herdr-app package bump (nixos_config, owner of that
  work to be agreed on the agent bus).

## Constraints

- Only documented `herdr-app` commands and `hc` calls; no reading the app's
  private files (`view.json`, `seen.json`) beyond what the plugin does today.
- Never close a space, stop the core or change the app's config from the plugin.
- Keep the plugin working when herdr-app or hc is missing or not running.
- Do not break anything: classic herdr sessions are unchanged.

## Open questions

1. What does `agent.focus --terminal` do today for a paneless sub-agent? Check
   live with a throwaway sub-agent before the spec chooses between
   `terminal.peek` and something else.
2. Should a config error also turn the bar badge red, or only show in the
   tooltip, card and menu? Proposed: tooltip, card and menu only, because it is
   not an agent needing the owner.
