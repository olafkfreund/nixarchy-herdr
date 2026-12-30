---
status: draft
issue: 48
spec: spec/2026-12-30-48-remote-config.md
# coders: none. The steps build on each other, so the manager does them in one session.
reviewers:
  - codex          # plan review: agent-team is on and steps 1 to 3 are heavy
  - codex (diff)   # diff review by a provider that did not write the code
  - agy (diff)     # the owner's overall plan asks for a second diff review of this task
tiers:
  1: "heavy — reads and replaces a file on another machine; every refusal and race has a script case"
  2: "heavy — carries the file over ssh and decides what a broken connection meant; script cases"
  3: "heavy — the question before the write, and keeping the user's copy; script cases with a real terminal"
  4: "standard — one key in an existing view; node and headless tests"
  5: "standard — a local test against a real sshd on loopback"
  6: "light — README, AGENTS.md, key sheet, pictures and version, checked by the existing suites"
files:
  - bin/herdr-sessions
  - HostView.qml
  - HerdrModel.qml
  - HerdrActions.qml
  - Menu.qml
  - README.md
  - AGENTS.md
  - bin/herdr-menu-keys
  - manifest.json
  - preview.png
  - assets/*
  - docs/capture.*
  - .github/workflows/*   # only if the new script test needs a tool there
  - tests/*
  - intent/2026-12-30-48-remote-config.md
  - spec/2026-12-30-48-remote-config.md
  - plan/2026-12-30-48-remote-config.md
dependencies: []
---

# Plan: edit herdr's config on another machine

`e` on a host in the host view opens a terminal on this machine: the host's herdr
`config.toml` in the user's editor, then the difference, a question, a check by the herdr on
that host, a backup, and one move into place. This plan carries every decision of the approved spec.

## Decisions

### Facts measured on 2026-12-30 (herdr 0.9.5)

- `HERDR_CONFIG_PATH=<file> herdr config check` checks that file: `config: ok`, exit 0, or `config: issues found` and the reasons, exit 1. Unknown keys are issues. A missing path also gives `config: ok`.
- `herdr server reload-config` makes a running server read its config; it is never run here.
- Home Manager's config is a link whose real path is in `/nix/store`.

### Three script commands

**`config-read`** (read-only). With `--host` it runs on the host through `remote_script`, and the answer is checked again here.

- The file: `$HERDR_CONFIG_PATH`, else `$XDG_CONFIG_HOME/herdr/config.toml`, else `$HOME/.config/herdr/config.toml`. Only an absolute path counts.
- Answer: `{ok, sha, real, managed, content}`. `sha` is the SHA-256 of the bytes, `none` without a file. `content` is base64. `managed` is `""`, `nix` (real path in `/nix/store`) or `read-only` (file or folder not writable, or another owner).
- Refused: over 256 KB, not a regular file, a link to nothing, not UTF-8, or control characters other than tab, newline and carriage return.

**`config-write <old sha> <file>`** with `--host` only. Here it checks the file as above, works out its SHA-256 and sends it. On the host, `config-write <old sha> <new sha>` does, in this order:

1. The lock: `flock`, tried once, on `$HOME/.cache/omarchy-herdr/config.lock`. The lock file is never removed.
2. The real file. Refuse a managed, read-only or foreign-owned one.
3. Its SHA-256 must be `<old sha>`: "the file changed on the host while you were editing".
4. The candidate beside it (`.config.toml.XXXXXX`), with the old one's permissions, or 600 without a file; the folder is made if needed. Its SHA-256 must be `<new sha>`.
5. `herdr config check` on the candidate, 5 seconds. Only exit 0 with `config: ok` goes on. Otherwise the answer has `refused: true` and the reasons, cleaned and cut to 2000 characters.
6. The backup `config.toml.bak-<UTC time>` with the old permissions, made without overwriting (a number is added), and compared with the old bytes. None without an old file.
7. The second look: link, real path, inode, owner, permissions and content as read; still writable.
8. `sync` the candidate, then `mv -fT` into place. Answer `{ok, backup}`.

The unfinished candidate is removed on every normal end, as `HOSTS_NEW` is. A backup stays. A forced kill can leave a hidden `.config.toml.XXXXXX`; the config itself is whole.

**`config-edit`** with `--host`, in a terminal. It prints text and not JSON, and starts the two others as child processes:

1. Read. A failure prints its reason.
2. `managed` set: say why, with the real path, and show the file with `LESSSECURE=1 less` with no `LESS` options from outside, so control codes stay inert. Stop.
3. Copy to a new folder `$HOME/.cache/omarchy-herdr/config/<host>.XXXXXX/`, mode 700, `config.toml` 600.
4. `$VISUAL`, else `$EDITOR`, else `nano`, else `vi`. The variable may hold arguments, as git allows.
5. Unchanged: "Enter looks again, q stops".
6. Check the text, show `diff -u`, ask `Save this on <host>? [y/N]`. Only `y` or `yes`; end of input means no.
7. Write. `refused`: show the reasons and ask `Edit again? [Y/n]`. End of input means no.
8. Say where the backup is and name `herdr server reload-config`.

- The copy is removed after a save, or if nothing was changed. Otherwise it stays, and its path is printed last.
- The terminal waits for Enter before it closes.
- HUP, INT and TERM leave the copy.

### Sending

`remote_script` gets an optional file whose text goes before the script on stdin: the one line
`HERDR_NEW_CONFIG=<base64>`. Not an argument, because other users can read those. Base64 has no
character bash acts on. The commands are all inside the script's final `case`, which bash does not
start before it has read its `esac`, so a cut-off script does nothing.

No proper answer after sending: read the host once more. SHA equal to the new one: "saved". Equal to
the old one: "not saved". Anything else, or no answer: "could not tell; look at the host", and the copy stays.

### The menu

`e` in the host view, on a listed host: `HerdrActions` runs `--host <host> config-open`, which starts the
terminal with `config-edit`, and the menu closes when that worked. On a suggestion `e` says "add the host first".
`config-open` uses the launcher part of `show_session`, moved into a function that both call, and the window
id `org.omarchy.herdr`, so the user's window rules apply. `window_map` must not take that window for a session.

### Limits

- An editor on the host that saves between 7 and 8 is not noticed. The backup holds the older state.
- Access lists and extra attributes are not copied. Permissions are.
- Backups are not cleaned up.
- The host needs `flock`, `sha256sum`, `base64` and `iconv` for this; if one is missing, the answer names it.
- With the demo on, all four commands change and start nothing.

## Done when

| Outcome | Proven by | When |
|---|---|---|
| O1 One key opens the host's config in the user's editor | `tests/host-view.sh` for the key; script cases for the terminal and the editor | pre-merge |
| O2 The difference is shown and asked about; without a yes nothing is written | script cases: Enter, n, end of input, HUP at the question | pre-merge |
| O3 A file herdr does not accept is never put in place | script cases: broken, unknown key, no config check, hanging | pre-merge |
| O4 A file changed meanwhile is left alone | script cases: before the write, and between check and move | pre-merge |
| O5 Always one complete file on the host, and the user's copy is kept | script cases: each step failing, ssh ended at three points, killed writer; `tests/config-ssh.sh` | pre-merge |
| O6 The replaced file stays as a backup and is named | script cases: equal bytes, two saves in one second | pre-merge |
| O7 Managed files are not edited, with the reason and the origin | script cases: store link, two links, read-only, foreign owner by a fake stat | pre-merge |
| O8 Host text is checked, limited and cleaned; no content in menu or log | script cases: forged, huge, not UTF-8, control characters; a marker searched for in all output | pre-merge |
| O9 The key is documented | `node tests/docs.cjs` | pre-merge |
| O10 It works in the real menu on a host the owner chooses | the owner, after the merge | post-merge |

## Steps

1. `bin/herdr-sessions`, next to `hosts_change` (line 1205) and the dispatcher at the end: `config-read` and the host side of `config-write` → verify by new cases in `tests/herdr-sessions.sh` with a fake herdr that reads `HERDR_CONFIG_PATH`; each refusal compares link, content, permissions and leftovers; the lock and the second look are taken out in copies and the cases must fail.
   Deps: none
   Traps: `cleanup` runs through one EXIT trap; `/nix/store` is replaced by `HERDR_TEST_STORE` in tests; no command after the final `case`; `set -e` inside `||` is off.
   Skills: none
2. `bin/herdr-sessions`, `remote_script` (line 868) and the `--host` side of both commands → verify by script cases with the fake ssh running the script in another temporary home: whole, cut off in the prefix, in the script and in the answer; what ssh was given holds no config text.
   Deps: 1
   Traps: `list` and `health` share `remote_script`, and their cases stay as they are; `ulimit -f` there also limits the answer file.
   Skills: none
3. `bin/herdr-sessions`: `config-edit`, `config-open`, and the launcher taken out of `show_session` (line 955) → verify by script cases with a pseudo-terminal (`script -qec`) and a fake editor, and the present `open` cases unchanged.
   Deps: 2
   Traps: read answers from the terminal and not from stdin of a child; the panel's umask goes to the terminal as today; `window_map` reads every command line with "herdr" in it.
   Skills: none
4. `HostView.qml:296` `handleTextKey`, its footer, `Menu.qml` and the action's name in `HerdrActions.qml`/`HerdrModel.qml` where needed → verify by `node tests/host-view.cjs` and `bash tests/host-view.sh` with real keys.
   Deps: 3
   Traps: a QML function used in node tests keeps its two-space indentation; `e` does nothing while a question or a save is open.
   Skills: none
5. `tests/config-ssh.sh` (new): a real `sshd` as this user on a free loopback port, own keys, own `known_hosts`, a temporary home → verify by a save, a refused file, a changed file, and a connection ended in the middle.
   Deps: 3
   Traps: the script's ssh options stay; a wrapper adds `-F` and never reads `~/.ssh`; skipped, saying so, where there is no sshd; the server is ended on every exit.
   Skills: none
6. `README.md`, `AGENTS.md`, `bin/herdr-menu-keys`, `manifest.json` 2.0.0, pictures → verify by `node tests/docs.cjs` and `docs/capture.sh`.
   Deps: 4
   Traps: the repository is public: invented host names only.
   Skills: none

## Post-merge

1. O10: the owner names a host, and edits its config from the real menu.

## Tests

All node suites, `tests/herdr-sessions.sh`, every headless harness, `tests/config-ssh.sh`, `docs/capture.sh`
and shellcheck of the three CI files. Expected: no failure. No real host, and no real config, is touched.

## Rollback

Revert the PR. Older versions ignore what stays: backups on hosts, `config.lock`, and kept copies in
`~/.cache/omarchy-herdr/config`. A config is put back by moving its backup over it.

## Deviations

None yet.

## Evidence

None yet.

## Review triage

None yet.
