---
status: approved
issue: 39
intent: intent/2026-12-10-39-agent-explain.md
---

# Spec: show why a classic herdr agent needs you

## Design

### What herdr gives us

`herdr [--session <name>] agent explain --json <pane>` (herdr 0.9.5) is
read-only. Fields this design uses, checked on p620 against a live Claude pane:

- `agent`, `state`;
- `matched_rule`: `{id, priority, region, state}`, or null;
- `evaluated_rules[]`: each has `id`, `matched`, and `evidence.region_preview`.
  `region_preview` is the screen text that rule looked at;
- `fallback_reason`, `warning`, `visible_blocker`.

An unknown pane answers on stdout, with exit 0:

```json
{"error":{"code":"agent_not_found","message":"agent target w4:x9 not found"}}
```

The full JSON is large: it holds every rule's preview of the screen. Only the
matched rule's preview is the "why".

### `bin/herdr-sessions explain <session> <pane>` (new, read-only)

- **Arguments:** validated exactly as `cmd_focus` validates them
  (`valid_session_name`, `valid_pane_id`). `--host` works as it does for
  `focus`.
- **Command:** runs `herdr [--session <name>] agent explain --json <pane>`.
  - Locally it goes through `bounded 4`.
  - Remotely it goes through `ssh_run "<quoted command>" 4`.
  - Both read `</dev/null`, the same pattern as `cmd_focus`
    (`bin/herdr-sessions:938`).
- **Output:** one JSON line, built with `jq`:

  ```json
  {"ok":true,"agent":"claude","state":"blocked","rule":"permission_prompt",
   "region":"prompt_box_body","evidence":"Allow edit to src/x.rs? 1. Yes 2. No",
   "note":""}
  ```

  - `evidence` is the matched rule's `region_preview`, made safe:
    - control characters other than newline are dropped;
    - it is cut to 8 lines and 600 characters, with `…` when cut.
  - `rule` and `region` come from `matched_rule`. They are `""` when it is null.
  - `note` is `fallback_reason`, else `warning`, else `""`, cut to 200
    characters.
  - Each string is cut by `jq`, so no shell expansion touches the text.
- **Errors**, as `die` messages: the same `{"ok":false,"error":…}` shape every
  command uses.
  - herdr's own `{"error":{"message":…}}` gives that message, cut to 200
    characters.
  - An exit with `unrecognized subcommand` or `explain` in the usage text gives
    "this herdr cannot explain agents (needs 0.9.5 or later)".
  - A timeout gives "timed out: explain".
  - Remote exit 255 gives "<host> is unreachable".
  - Output that is not JSON gives "unexpected output from herdr".
- **Dispatcher:** an `explain)` arm.
  - In demo mode, a canned answer: a blocked "permission" example, no call.
  - Otherwise, `cmd_explain`.
  - `require_tools` already requires `herdr` for it (the `*` arm).
- **No write, and no new file.** It also needs no `RUN_DIR`.

### Model (`HerdrModel.qml`): per-surface view state

- **New state:**
  - `explainKey` (string): `agentKey(session, pane)` of the row asked about;
  - `explainText` (string);
  - `explainPending` (bool);
  - `explainGen` (int).
- **One `Process` per model, `explainProc`.** The script runs read-only, so it
  needs no `HerdrActions` slot. That also means it never blocks or waits behind
  an action or a kill.
- **`requestExplain()`** acts on the agent under the cursor:
  - If it is an app row, or no agent, it does nothing. App rows already show
    their kind.
  - If the same key is already shown, it hides it (toggle).
  - Otherwise it sets the key, `explainPending = true`, and "explaining…".
  - It bumps `explainGen` and starts
    `[script, (--host h), explain, session.name, agent.pane]`.
  - If a run is already going, it stops it first. The bumped gen drops the late
    answer.
- **The result** is applied only if its gen is current. `explainText` becomes:
  - on success, `"<state> · <rule>"`, then the evidence, then the note;
  - on failure, the error.
- **Hiding:** the panel closing (`onOpenedChanged`), and the cursor moving off
  the agent, both clear the key. A rebuild that keeps the row (same key) keeps
  the block.
- **Text is plain.** It is shown with `textFormat: Text.PlainText`, so nothing
  in the evidence can render as markup or a link.

### Card (`Card.qml`), used by the dropdown, the pinned card and the menu

- **The `w` key** calls `panel.requestExplain()`, next to the existing `i` key.
  `w` is unused in `Card.qml`, `Menu.qml` and `Panel.qml`.
- **The agent row delegate** gets a block under it, shown when
  `panel.agentKey(session, agent.pane) === panel.explainKey`. The block shows:
  - `explainText` in the card's small, dim style, in the mono family the reply
    uses;
  - plain text, wrapped, at most 8 lines (already capped by the script).

  It takes space in the column, so the keyboard scroll keeps it in view
  (`showRow`).
- **No mouse button.** This matches `a` and `i`, which are keys only.

### Docs and keys

- `README.md` key list: `w`, "why this agent is in its state (herdr agent
  explain); press again to hide". It notes classic herdr only.
- The `bin/herdr-menu-keys` sheet gets the same line.
- The footer hint line is unchanged, to keep it to one line. `?` lists the key.

## Alternatives rejected

- **Explain every blocked agent on each poll and show it inline.** That is one
  extra herdr call per blocked agent per poll, and an ssh call per remote agent.
  The bar would pay for something you rarely read. The intent requires zero cost
  when nobody asks.
- **Show it in the `actionError` line.** That is one line, and it gets cleared by
  other actions. The evidence is several lines.
- **Run it through a `HerdrActions` slot.** It would make a read wait behind a
  running action or kill, and its result path (`onResult`) only carries
  `note`/`error`. A per-model process is simpler, and nothing it does needs to
  outlive the model.
- **Pass the full JSON to QML.** It is large and holds every rule's screen
  preview. Only the matched rule's preview is the answer.
- **The text form of `explain`.** It is meant for people and not stable to
  parse. The JSON form has named fields.

## Risks

- **Screen text on display.** The evidence is a few lines of the agent's own
  terminal: on demand, in the panel of the machine whose screen it is (or the
  menu that already reaches that host). It is not logged or stored. It is shown
  as plain text, so markup in it does nothing.
- **Older herdr.** A host whose herdr predates `explain` gets one clear message,
  and nothing else changes.
- **A slow remote host.** Its call is bounded to 4 s by the same ssh path as
  `focus`. A second `w` stops the first run.
- **Layout.** The block adds height under a row. The menu's height budget and the
  dropdown's scroll already handle tall content, and the live check confirms it.
- **The JSON shape changing in a later herdr.** Missing fields give `""`, so the
  line degrades to "<state>" rather than failing.

## Verification

- **`tests/herdr-sessions.sh`.** The fake herdr answers `agent explain --json`.
  New cases:
  - a local success: fields, evidence from the matched rule only;
  - a non-default session passes `--session`;
  - a remote call through the fake ssh;
  - herdr's `{"error":…}`;
  - the unknown-subcommand path;
  - a timeout;
  - bad pane or session arguments are refused before any call;
  - control characters dropped, and the 8-line and 600-character caps;
  - demo mode answers with no herdr call.
- **`tests/ui-model.cjs` / `session-actions.cjs`:**
  - `w` on a classic agent starts the right command, local and remote;
  - `w` again hides;
  - an app row and no row do nothing;
  - a stale gen is dropped;
  - closing and moving the cursor hide it;
  - the block's text is set as success, then error.
- **`tests/ui-card.cjs`:** the `w` key is wired; the block uses
  `Text.PlainText`.
- **`tests/qml-load.sh`:** compiles.
- **Live** (microVM, `nixarchy-desktop`, which has classic herdr):
  - `w` on a herdr pane shows a block, or herdr's own error for a plain shell
    pane;
  - demo mode shows the canned blocked example;
  - the menu's height stays within budget;
  - the shell log is clean.

  A real blocked agent needs a coding agent in the VM. If one cannot run there,
  that one check is recorded as pending, and the p620 output above stands as
  the shape it was built against.
