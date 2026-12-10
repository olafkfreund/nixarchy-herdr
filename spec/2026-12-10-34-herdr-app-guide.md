---
status: approved
issue: 34
intent: intent/2026-12-10-34-herdr-app-guide.md
---

# Spec: use the Herdr app the way its own guide says

## Findings that shape the design (checked 2026-12-10)

- `herdr-app commands` (0.1.18 and 0.1.21) describes `agent.focus {terminal}` as
  "Show an agent (sub-agents too)". `terminal.peek` is "peek at a running
  terminal over the tab, with keep-as-tab and close controls": a temporary
  overlay, not the app's way to show an agent. **Intent question 1 is answered:
  the plugin's Enter (`app-focus` → `agent.focus --terminal <addr>`,
  `bin/herdr-sessions:1327-1338`) is already the documented call for
  sub-agents.** Not yet seen live with a real sub-agent (none were running).
- 0.1.21 (downloaded to scratch, hash matches `latest.json`, run headless with
  a scratch home) has the same arguments for `agent.focus`, `space.new` and
  `terminal.peek`. Its only new commands are `app.download_update`,
  `app.restart` and `terminal.send_key`. Its skill still describes
  `herdr-app status` as reporting "file/mod errors".
- `herdr-app status` today returns
  `{agent, errors, floats, focused_pane, font_size, layout, overlays, space, tab, ui_font_size, zoom}`
  with `errors: []`. The shape of a non-empty entry is not documented in
  `AGENTS.md` or `herdr.d.ts`. The guide names the files that can fail:
  layouts, `keys.json`, `settings.json`, `programs.json`, and mods.

## Design

### D1. Sub-agents: keep `agent.focus`, prove it

No behaviour change. Add a test asserting that Enter on a sub-agent row calls
`app-focus` with the sub-agent's own address, and a live check (Verification)
that the window shows it. If the live check shows `agent.focus` does not show a
paneless sub-agent, the plan falls back to `terminal.peek` for rows whose
terminal has no pane, and records that as a deviation.

### D2. App config errors, in the tooltip, card and menu

1. `bin/herdr-sessions app-list`: after `herdr-app ls` succeeds (the window is
   running), call `bounded 1 herdr-app status`. Read `.errors` and normalise
   each entry to one short line:
   - a string stays as it is;
   - an object becomes its first present field of `file`, `path`, `name`,
     `mod`, then `: `, then `message` or `error` (or the object as compact JSON
     when none of those exist);
   - control characters stripped, each line capped at 120 characters, at most
     3 lines plus a count of the rest.

   Output `appErrors: [..]` and `appErrorCount: n` in the app-list JSON. When
   the window is closed, `status` fails or times out, or `.errors` is missing,
   output `appErrors: []` and change nothing else. A failed `status` never
   marks the app data stale and never fails `app-list`.
2. `HerdrModel.qml`: `appErrors` / `appErrorCount` properties, set from the
   payload, cleared when hc or the app is absent.
3. Tooltip (`Panel.qml`): one extra line, `Herdr app: <n> config error(s)`,
   followed by the first line.
4. Card and menu: one line under the header, in the error colour already used
   for the `error` state: `Herdr app config: <first line> (+n more)`. Hidden
   when there are none. Accessible name equals the text.
5. Not on the badge, not in its colour, not in the need count (intent Q2,
   owner's approval).
6. README: a sentence in "Desktop app (herdr-core)" that the plugin shows the
   app's config errors, and that `ctrl-alt-shift-escape` in the app resets a
   broken layout or keys file (from the guide).

### D3. Works with 0.1.18 and 0.1.21

The commands the plugin uses are unchanged in 0.1.21 (above). `herdr-app ls` and
`status` need a running window, so their 0.1.21 shapes are checked when
nixos_config bumps the package (not this issue). This issue adds test fixtures
for `ls` with and without `sub_agents`, and for `status` with and without
`errors`. The parser already ignores unknown fields.

## Alternatives rejected

- **`terminal.peek` for every sub-agent:** an overlay that the person must close;
  the app documents `agent.focus` for sub-agents. Kept only as the fallback in D1.
- **Reading `<name>.error` files in `~/.config/herdr-app`:** depends on
  `HERDR_APP_HOME`, misses mod errors, and duplicates what `status` reports.
- **Error on the badge:** owner chose tooltip, card and menu only.
- **A notification when an error appears:** the intent rules out new
  notifications.

## Risks

- One more `herdr-app` call per app refresh, bounded at 1 s and only while the
  window runs. On a hung window it adds up to 1 s to that refresh. p620 and
  razer.
- The non-empty `errors` entry shape is unknown; D2's normalising covers
  strings and objects, and the live check pins the real shape into a fixture.
- A misread `status` must not hide agents: the error path is separate from the
  agents path and tested for that.

## Verification

- `node tests/*.cjs`, `bash tests/herdr-sessions.sh`, shellcheck, and
  `bash tests/qml-load.sh` pass.
- New cases with a fake `herdr-app`: `status` with string errors, object errors,
  more than 3 errors, no `errors` key, a timeout, and a closed window; `app-list`
  still returns the agents in every case.
- Live, in a microVM (as in #23), never by breaking the owner's own files:
  1. Start herdr-app, write an invalid `keys.json` in its home; the card and
     menu show the line, the tooltip shows the count, the badge is unchanged.
     Fix the file; the line goes. Record the real entry shape as a fixture.
  2. An agent starts a sub-agent with `hc run`; Enter on the sub-agent's row
     shows it in the window (`herdr-app shot`).
