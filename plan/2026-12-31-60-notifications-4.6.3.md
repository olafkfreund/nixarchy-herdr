---
status: approved
issue: 60
tiers:
  1: "standard: how a notification is sent, with a check against both forms of the command"
reviewers:
  - "codex (diff): agent-team diff review, together with the plan"
files:
  - plan/2026-12-31-60-notifications-4.6.3.md
  - HerdrStore.qml
  - tests/settings-view.cjs
  - tests/settings-view.qml
  - manifest.json
  - README.md
dependencies: []
---

# Plan: notifications on Omarchy 4.6.3

## Why

The plugin sends its notifications with `--body-text`. Only the edge version of Omarchy has that option. On
4.6.3 `omarchy-notification-send` stops with "Unknown option: ...", so no notification appears. It is so since 1.11.0.

## Proposed outcome

- **O1.** A notification appears on Omarchy 4.6.3 and on edge, with the same text.
- **O2.** An agent's title still cannot add markup, a link or an option.
- **O3.** The version is 2.0.1.

## Design

The body goes as the second plain argument, which both versions take. There it is read as markup, and an
argument that looks like an option is one. So, for the summary and the body alike, in an agent's title:

- `<`, `>` and `&` are replaced, as the summary does today;
- `://` becomes `:` and two U+2215, because the desktop makes links of web addresses.

A body that lists agents begins each line with "• ", so it never starts with a title. Session names are checked
by the script and hold none of these characters.

Rejected: asking the command which options it has, or trying one form and then the other. Two ways, and one of
them always untested on the machine at hand.

## Done when

| Outcome | Proven by | When |
|---|---|---|
| O1 it appears on both | the arguments the plugin sends, given to both real commands with a stand-in `busctl` | pre-merge |
| O2 no markup, link or option | `tests/settings-view.cjs` | pre-merge |
| O3 the version | `manifest.json`, the release | pre-merge |

## Steps

1. `HerdrStore.qml` (`alertFor`, `alertText`), both tests, `manifest.json`, `README.md` ("What's new"). → verify by `node tests/settings-view.cjs`, `bash tests/settings-view.sh`, and both real commands with a stand-in `busctl`
   Deps: none
   Traps: no test sends a real notification
   Skills: none

## Post-merge

1. The tag and release 2.0.1, and the pin in nixarchy#2493.

## Tests

The three CI commands of `AGENTS.md`, and the harnesses.

## Rollback

Revert the pull request.

## Deviations

- Step 1: names of sessions are treated like titles. The name of a space in the desktop app is free text, unlike what the design says.
- O3: the release is made after the merge; before it, `manifest.json` alone proves the version.

## Evidence

- 1: `node tests/settings-view.cjs`, `bash tests/settings-view.sh`, `bash tests/qml-load.sh` → exit 0
- 1 red: `node tests/settings-view.cjs` before the change → AssertionError
- 1 red: the old arguments given to the 4.6.3 command → "Unknown option: In Workspace 3"
- O1: the new arguments given to the 4.6.3 and the edge command, with a stand-in `busctl` → the same call from both
- O2: `node tests/settings-view.cjs` → no `<`, `>`, `&` or `://` from a title, and no line starts with one
- O3: `jq .version manifest.json` → 2.0.1

## Review triage

- codex-diff r1: 2 findings
- codex-diff r1 F1 [blocker] the name of a desktop-app space can add markup or a link => fixed (HerdrStore.qml)
- codex-diff r1 F2 the release cannot prove O3 before the merge => fixed (plan/2026-12-31-60-notifications-4.6.3.md)
