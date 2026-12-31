---
status: approved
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

### The script commands

**`config-read`** (read-only). With `--host` it runs on the host through `remote_script`, and the answer is checked again here.

- The file: `$HERDR_CONFIG_PATH`, else `$XDG_CONFIG_HOME/herdr/config.toml`, else `$HOME/.config/herdr/config.toml`. Only an absolute path counts.
- Answer: `{ok, state, sha, real, managed, content}`. `sha` is the SHA-256 of the bytes. `state` is one SHA-256 over link text, real path, device, inode, owner, group, permissions and `sha`, or over the path and "none" without a file. `content` is base64. `managed` is `""`, `nix` (real path in `/nix/store`) or `read-only` (file or folder not writable, or another owner).
- Refused: over 256 KB, not a regular file, a link to nothing, not UTF-8, or control characters other than tab, newline and carriage return.

The answer's decoded bytes are checked here again, against `sha` too, before an editor, `diff` or `less` gets them.

**`config-write <state> <file>`** with `--host` only; without it, refused. It checks the file as above, works out its
SHA-256 and sends it to **`config-receive <state> <new sha>`** on the host, which works only when the script came on
stdin with `HERDR_NEW_CONFIG` set. Both arguments must be 64 hex digits. In this order:

1. The lock: `flock`, tried once, on `$HOME/.cache/omarchy-herdr/config.lock`. The lock file is never removed.
2. The real file. Refuse a managed, read-only or foreign-owned one.
3. Its state must be `<state>`: "the file changed on the host while you were editing".
4. The candidate beside it (`.config.toml.XXXXXX`), mode 600; the folder is made if needed. Its SHA-256 must be `<new sha>`.
5. `herdr config check` on the candidate, 5 seconds. Only exit 0 with `config: ok` goes on. Otherwise the answer has `refused: true` and the reasons, cleaned and cut to 2000 characters.
6. The backup: a hidden copy with the old permissions, compared with the old bytes, then `mv -nT` to `config.toml.bak-<UTC time>`. If that name is taken, a number is added. None without an old file.
7. The candidate gets the old permissions, then `sync`.
8. The second look: the state is still `<state>`, the target still writable and not managed, the candidate's SHA-256 still `<new sha>`, and at most 12 seconds since the start.
9. `mv -fT` into place. Answer `{ok, backup}`.

The hidden copies are removed on every normal end, as `HOSTS_NEW` is. A finished backup stays. A forced kill can leave a hidden `.config.toml.XXXXXX`; the config itself, and every file named `config.toml.bak-…`, is whole.

**`config-edit`** with `--host`, in a terminal. It prints text and not JSON, and starts the two others as child processes:

1. Read. A failure prints its reason.
2. `managed` set: say why, with the real path, and show the file with `LESSSECURE=1 less` with no `LESS` options from outside, so control codes stay inert. Stop.
3. Copy to a new folder `$HOME/.cache/omarchy-herdr/config/<host>.XXXXXX/`, mode 700, `config.toml` 600.
4. `$VISUAL`, else `$EDITOR`, else `nano`, else `vi`. The variable may hold arguments, as git allows.
5. Unchanged: "Enter looks again, q stops".
6. Copy the file to a snapshot beside it and use only that from here on: check its text, show `diff -u` with carriage returns, other control characters and text-direction marks made visible, ask `Save this on <host>? [y/N]`. Only `y` or `yes`; end of input means no.
7. Write the snapshot. `refused`: show the reasons and ask `Edit again? [Y/n]`. End of input means no.
8. Say where the backup is and name `herdr server reload-config`.

- The copy is removed after a save that the host confirmed, if it still equals the snapshot, or if nothing was changed. Otherwise it stays, and its path is printed last.
- Paths, backup names and reasons from the host are cleaned and cut before they are printed.
- The terminal waits for Enter before it closes.
- HUP, INT and TERM leave the copy.

### Sending

`remote_script` gets an optional file whose text goes before the script on stdin: the one line
`HERDR_NEW_CONFIG=<base64>`, unwrapped (`base64 -w0`). Base64 has no character bash acts on. The content goes from
file to file and through stdin, never as an argument, here or there: others can read arguments, and 256 KB are too
long for one. Bash does not start the script's final `case` before it has read its `esac`, so a script cut off before
that writes nothing. Cut off after it, the write may have run.

The write gets 25 seconds in all, `list` and `health` keep 8. `remote_script` ends the script when ssh fails, so
`config-write` starts it in a child and reads the result.

No proper answer after sending: read the host once more. If the content is the new one: "the new file is in place;
the host did not say where the backup is". Anything else: "could not tell whether it was saved; it may still finish.
Look again in a moment". Never "not saved", because the writer may be just before its move. The copy stays in all these cases.

### The menu

`e` in the host view, on a listed host: `HerdrActions` runs `--host <host> config-open`, which starts the
terminal with `config-edit`, and the menu closes when that worked. On a suggestion `e` says "add the host first".
`config-open` uses the launcher part of `show_session`, moved into a function that both call, and the window
id `org.omarchy.herdr`, so the user's window rules apply. `window_map` must not take that window for a session.

### Limits

- An editor on the host that saves between 8 and 9 is not noticed. The backup holds the older state.
- Access lists and extra attributes are not copied. Permissions are.
- Backups are not cleaned up.
- The host needs `flock`, `sha256sum`, `base64` and `iconv` for this; if one is missing, the answer names it.
- With the demo on, all these commands change and start nothing.

## Done when

| Outcome | Proven by | When |
|---|---|---|
| O1 One key opens the host's config in the user's editor | `tests/host-view.sh` for the key; script cases for the terminal and the editor | pre-merge |
| O2 The difference is shown and asked about; without a yes nothing is written | script cases: Enter, n, end of input and HUP send no write, y sends exactly one; a copy changed while the question is open is not sent | pre-merge |
| O3 A file herdr does not accept is never put in place | script cases: broken, unknown key, no config check, hanging | pre-merge |
| O4 A file changed meanwhile is left alone | script cases: content, permissions, inode and a link turned to a file with the same bytes, before the write and between check and move | pre-merge |
| O5 Always one complete file on the host, and the user's copy is kept | script cases: each step failing, a lost answer, a writer that moves after the second read, a killed writer; one recorded run of `tests/config-ssh.sh` | pre-merge |
| O6 The replaced file stays as a backup and is named | script cases: equal bytes, two saves in one second, a copy that fails half-way | pre-merge |
| O7 Managed files are not edited, with the reason and the origin | script cases: store link, two links, link to nothing, read-only file and folder, foreign owner by a fake stat, managed only after the read; no editor and no write starts | pre-merge |
| O8 Host text is checked, limited and cleaned; no content in menu or log | script cases: forged, huge, not UTF-8, control characters; a marker absent from the menu's JSON, logs, arguments and stderr, and present in the difference | pre-merge |
| O9 The key is documented | `node tests/docs.cjs`, which must fail without `e` in each of README, AGENTS.md and the printed sheet | pre-merge |
| O10 It works in the real menu on a host the owner chooses | the owner, after the merge | post-merge |

## Steps

1. `bin/herdr-sessions`, next to `hosts_change` (line 1205) and the dispatcher at the end: `config-read` and the `config-receive` → verify by new cases in `tests/herdr-sessions.sh` with a fake herdr that records the path and the bytes it checked; each refusal compares link, content, permissions and leftovers; the lock and the second look are taken out in copies and the cases must fail.
   Deps: none
   Traps: `cleanup` runs through one EXIT trap; `/nix/store` is replaced by `HERDR_TEST_STORE` in tests; no command after the final `case`; `set -e` inside `||` is off.
   Skills: none
2. `bin/herdr-sessions`, `remote_script` (line 868) and the `--host` side of both commands → verify by script cases with the fake ssh running the script in another temporary home: whole at 256 KB, with and without a last newline; cut off in the prefix, just before and just after `esac`, and in the answer; no payload and a wrong one; `config-receive` without stdin refused; no config text in any argument.
   Deps: 1
   Traps: `list` and `health` share `remote_script`, and their cases stay as they are; `ulimit -f` there also limits the answer file.
   Skills: none
3. `bin/herdr-sessions`: `config-edit`, `config-open`, and the launcher taken out of `show_session` (line 955) → verify by script cases with a pseudo-terminal (`script -qec`) and a fake editor, end of input at each question, and the present `open` cases unchanged. `window_map` with this terminal open for a host named `herdr` finds no session.
   Deps: 2
   Traps: read answers from the terminal and not from stdin of a child; `script` writes to `/dev/null` and leaves no `typescript`; the panel's umask goes to the terminal as today; `window_map` reads every command line with "herdr" in it.
   Skills: none
4. `HostView.qml:296` `handleTextKey`, its footer, `Menu.qml` and the action's name in `HerdrActions.qml`/`HerdrModel.qml` where needed → verify by `node tests/host-view.cjs` and `bash tests/host-view.sh` with real keys: one start for a host, none for a suggestion; the menu stays open when it fails, and only the asking menu closes when it works.
   Deps: 3
   Traps: a QML function used in node tests keeps its two-space indentation; `e` does nothing while a question or a save is open.
   Skills: none
5. `tests/config-ssh.sh` (new): a real `sshd` as this user on a free loopback port, own keys, own `known_hosts`, a temporary home → verify by a save, a refused file, a changed file, and a connection ended in the middle. Its `ForceCommand` starts every command with an empty environment, the temporary `HOME`, cache and config paths and the fake herdr; the test reads these paths back before the first write and stops if one is not in its folder. The default, XDG and `HERDR_CONFIG_PATH` places are each used once.
   Deps: 3
   Traps: the script's ssh options stay; a wrapper adds `-F` and never reads `~/.ssh`; skipped, saying so, where there is no sshd, which proves nothing: O5 needs a run that passed; the server is ended on every exit.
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

- Step 2: `remote_script` is split instead of started in a child: `remote_run` returns ssh's status and
  `remote_script` ends the script on it, as before. A child would have outlived a stopped parent.
- Step 1: a backup is named after the real file (`<name>.bak-<UTC time>`), which is not `config.toml` when a link leads elsewhere.
- Step 1: the answer of `config-read` also has `there`, because an empty file and no file have the same bytes.
- Step 1: the group is kept as well as the permissions, and both come from what was read, not from the live file.
- Step 1: found by CI on Ubuntu 26.04: `readlink -f ""` answers with the current folder there, so the script did not see that it came over ssh, and refused every save. It no longer asks for an empty name (`bin/herdr-sessions`).
- Step 5: `bwrap` gives sshd another `/etc/passwd`, so the user's own shell and home take no part. Without it the test is skipped.

## Evidence

- 1: `bash tests/herdr-sessions.sh` in parts → 744 ok, 0 failed; cases 117 to 119 are new
- 1: cases 117 to 120 in an Ubuntu 26.04 container → saved; two cases failed once when this machine's disk stalled over 5 s, and passed when repeated
- 1 red: `bash tests/herdr-sessions.sh` on copies without the lock, the second look, the identity in the state, the candidate's last check, the deadline and the exit status → a case fails in each
- 2: `bash tests/herdr-sessions.sh` → cut off at five points, a lost answer, a late writer, 256 KB; the cases of `list` and `health` unchanged
- 2 red: `bash tests/herdr-sessions.sh` on a copy that does not send the file, and on one that does not compare what arrived → a case fails in each
- 3: `bash tests/herdr-sessions.sh`, case 120, in a pseudo-terminal → 57 ok, 0 failed
- 3 red: `bash tests/herdr-sessions.sh` on copies that send the live file, take Enter as yes, drop a newer copy, show raw text or edit a managed file → a case fails in each
- 4: `bash tests/host-view.sh` → all cases pass, `config` is new
- 5: `bash tests/config-ssh.sh` → 20 ok, 0 failed, over a real sshd on loopback, for which the user's home and shell are the test's own
- 6: `node tests/docs.cjs` → docs ok; without `e` in README, AGENTS.md or the sheet it fails
- O1: `bash tests/host-view.sh` → one start for a host, none for a suggestion; case 120 for the editor
- O2: `bash tests/herdr-sessions.sh` → case 120
- O3: `bash tests/herdr-sessions.sh` → case 117, five ways not to be accepted
- O4: `bash tests/herdr-sessions.sh` → case 118, four changes at two moments
- O5: `bash tests/config-ssh.sh` → the connection cut during the check: one whole file; cases 117 to 120
- O6: `bash tests/herdr-sessions.sh` → cases 117 and 119
- O7: `bash tests/herdr-sessions.sh` → cases 118 and 120
- O8: `bash tests/herdr-sessions.sh` → cases 117 to 120
- O9: `node tests/docs.cjs` → docs ok

## Review triage

- codex r1: 8 findings
- codex r1 F1 [blocker] the user can approve one difference and send other bytes => fixed (spec/2026-12-30-48-remote-config.md)
- codex r1 F2 [blocker] a matching SHA-256 does not name the file that was opened => fixed (spec/2026-12-30-48-remote-config.md)
- codex r1 F3 [blocker] one more read cannot prove "not saved" => fixed (spec/2026-12-30-48-remote-config.md)
- codex r1 F4 candidate and backup need checks of their own => fixed (spec/2026-12-30-48-remote-config.md)
- codex r1 F5 carriage returns hide changes, and the marker search cannot pass => fixed (plan/2026-12-30-48-remote-config.md)
- codex r1 F6 the way through stdin needs a full-size test and an exact limit => fixed (plan/2026-12-30-48-remote-config.md)
- codex r1 F7 the loopback test does not show that it is isolated => fixed (plan/2026-12-30-48-remote-config.md)
- codex r1 F8 several checks can pass with the feature broken => fixed (plan/2026-12-30-48-remote-config.md)
- codex-diff r1: 12 findings
- codex-diff r1 F1 [blocker] the fake host keeps XDG_CONFIG_HOME, so a test could write a real config => fixed (tests/herdr-sessions.sh)
- codex-diff r1 F2 [blocker] backup and new file can be readable by more people than the old one => fixed (bin/herdr-sessions)
- codex-diff r1 F3 [blocker] the question comes also when the difference could not be shown => fixed (bin/herdr-sessions)
- codex-diff r1 F4 "in place" rests on the host's word, and an empty file looks like none => fixed (bin/herdr-sessions)
- codex-diff r1 F5 an answer that is too large hides that the save may have worked => fixed (bin/herdr-sessions)
- codex-diff r1 F6 a save by an open editor during the cleanup is deleted => fixed (bin/herdr-sessions)
- codex-diff r1 F7 iconv lets bytes through that are no characters => fixed (bin/herdr-sessions)
- codex-diff r1 F8 text-direction marks in paths and reasons are not made visible => fixed (bin/herdr-sessions)
- codex-diff r1 F9 the loopback login runs the user's own shell first => fixed (tests/config-ssh.sh)
- codex-diff r1 F10 the window test cannot fail => fixed (tests/herdr-sessions.sh)
- codex-diff r1 F11 the backup-number test depends on the clock => fixed (tests/herdr-sessions.sh)
- codex-diff r1 F12 the README names backups wrongly for other file names => fixed (README.md)
- agy-diff r1: 4 findings
- agy-diff r1 F1 "Removing it" does not name the kept copies and the second lock => fixed (README.md)
- agy-diff r1 F2 an unexpected end of a child closes the terminal without naming the copy => fixed (bin/herdr-sessions)
- agy-diff r1 F3 an empty argument after config-open, and no test of e during a save => fixed (tests/host-view.qml) for the test; the argument is how every action without a name is started
- agy-diff r1 F4 AGENTS.md does not name the tools a host needs => fixed (AGENTS.md)
