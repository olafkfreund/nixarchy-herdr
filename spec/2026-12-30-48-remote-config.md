---
status: approved
issue: 48
intent: intent/2026-12-30-48-remote-config.md
---

# Spec: edit herdr's config on another machine

## Facts this rests on

Measured on 2026-12-30 with herdr 0.9.5, in a temporary home:

- `HERDR_CONFIG_PATH=<file> herdr config check` checks that file and not the normal one: `config: ok`, exit 0, or `config: issues found` with the reasons, exit 1. An unknown key counts as an issue. So does broken TOML, after which herdr uses its defaults.
- A path that does not exist also gives `config: ok`. The candidate must be known to be there.
- `herdr server reload-config` makes a running server read its config. It is a separate step.
- A config made by Home Manager is a link whose real path is in `/nix/store`.
- The script already runs itself on a host (`bash -s`, script on stdin), and `hosts_change` already has the lock, the refusals, the second look and the move that this needs.

## Design

### One command in a terminal

`e` on a host in the host view starts the user's terminal with `herdr-sessions --host <host> config-edit`,
and the menu closes. Editor, diff and question are all in that terminal. The menu draws
none of the file.

1. **Read** the file from the host with `config-read`. A host that fails says why, in the words the menu uses.
2. **Managed or read-only:** say so with the real path, and show the file in `less`, without a way to save. Stop.
3. **Copy** to a new private folder, `~/.cache/omarchy-herdr/config/<host>.XXXXXX/config.toml` (mode 700, file 600).
4. **Edit** with `$VISUAL`, else `$EDITOR`, else `nano`, else `vi`.
5. **No change:** "Enter looks again, q stops". An editor with its own window returns at once, so this must not end the edit.
6. **Take a snapshot** of the copy. The difference is made from it, and exactly these bytes are sent: an editor that is still open can save again meanwhile. Show `diff -u`, with control characters made visible, and ask `Save this on <host>? [y/N]`. Only `y` or `yes` goes on.
7. **Save** with `config-write`. If herdr refuses the file, show its reasons and offer to edit again.
8. **Say** where the backup is, and that a running herdr reads the file after `herdr server reload-config` on that host. That command is not run.

The private copy is removed after a confirmed save if it still equals the snapshot, or when nothing was changed. In every other case it
stays, and its path is the last thing printed. The terminal waits for Enter before it closes.

### On the host

Both commands run on the host as `list` does, and also need `flock` there for writing.
The file is `$HERDR_CONFIG_PATH`, else `$XDG_CONFIG_HOME/herdr/config.toml`, else `~/.config/herdr/config.toml`.

**`config-read`** answers `{ok, state, sha, real, managed, content}`: `content` as base64, `sha` of the bytes,
`state` as one SHA-256 over what the file is (link, real path, device, inode, owner, permissions and content, or that there is none), `managed` as `""`, `nix` or `read-only`. It refuses more than 256 KB, a file that
is not regular, a link to nothing, and text that is not UTF-8 or has control characters.

**`config-receive <state> <new sha>`**, in this order. It runs only from stdin on a host, so that nobody replaces this machine's config with it by accident:

1. Take the lock, once, without waiting.
2. Find the real file. Refuse a managed, read-only or foreign-owned one.
3. Refuse unless its state is `<state>`: "the file changed on the host while you were editing". The same bytes in another file are not the same file.
4. Write the candidate beside it, for this user only (600). Its sha must be `<new sha>`, or part of it was lost on the way.
5. Run `herdr config check` on the candidate. Anything but `config: ok` with exit 0 refuses it, with the reasons.
6. Copy the old file to a hidden name, compare the two, and only then give the copy its name `config.toml.bak-<UTC time>`, never over an existing one. A backup with that name is always complete.
7. Give the candidate the old permissions, and flush it to disk.
8. Look again: the state is still `<state>`, the candidate's sha is still `<new sha>`, and no more than 12 seconds have passed since the start.
9. Move it into place.

Whatever fails, the unfinished candidate is removed. A backup made before a failure stays: it is a complete copy.

### Sending the new file

The new file goes in front of the script on stdin, as one line `HERDR_NEW_CONFIG=<base64>`. Base64
has no character the shell could act on, so the file cannot become a command, and it is not in the
process list as an argument would be. A script cut off before
the `esac` of its last `case` runs nothing. Cut off after that, it may have run, and no answer comes.

**No answer after sending** does not mean that nothing was saved. The script then reads the host
once more. With the new content there it says "the new file is in place". With anything else it says that it could
not tell and that the save may still finish, because the other side may be just before its move. It never says "not saved", names no backup it was not told of, and keeps the copy in every one of these cases.

### What is shown

The host's answers are checked for shape and limited on this machine too. The content has to pass the
same text check here before an editor or `diff` gets it. Reasons and paths lose control characters and
are cut. Nothing of the content goes into the JSON the menu reads, or into a log.

With the demo on, `config-edit` says that it is a demo and does nothing.

## Alternatives rejected

- **Editing over ssh in the host's own editor:** no check before it takes effect, and no copy when the connection breaks.
- **`scp` or `sftp`:** another program to allow on the host, and still a second connection for the check.
- **The diff in the menu:** much new drawing for text from another machine, when a terminal has it already.
- **The new file as an argument:** other users on the host could read it in the process list.
- **Only the SHA-256 of the content as the check:** a link turned to another file with the same bytes would pass. Codex found this.
- **Saving a file with issues after a second question:** O3 says never, and herdr then falls back to its defaults.
- **Running `reload-config` after saving:** it changes a running server the user did not name. A line of text is enough.
- **Dropping only managed files that link to the store, and trying the rest:** a read-only file is refused by name too, before any editing.

## Risks

| Risk | What limits it |
|---|---|
| A bug damages a host's config | Steps 1 to 9, the backup, and a test for each refusal that compares link, content and permissions |
| An editor on the host saves between steps 8 and 9 | Not closed. The backup is the older state; the window is one compare and one move |
| The connection breaks in the middle | One move as the only change; the second read says what happened |
| The host sends a harmful text | UTF-8 and control-character check, size limit; an editor's own features, such as modelines, are the user's setup |
| herdr on the host is older and has no `config check` | Counts as "not accepted": nothing is saved |
| Backups pile up | Said in the README. They are small, and deleting them is the user's choice |
| Access lists and extra attributes on the file are lost | Said in the README; permissions stay |

## Verification

A fake `ssh` that runs the script in another temporary home, in CI. One local test starts a real `sshd` as this
user on a loopback port, with its own keys and a temporary home. No real host.

- O1: real keys in the host view: `e` starts the terminal with the right command for that host, and does nothing on a suggestion.
- O2: Enter, `n`, end of input and closing the terminal at the question: no write command reaches the host.
- O3: broken TOML, an unknown key, a herdr without `config check` and one that hangs: the old file is unchanged.
- O4: the content, the link and the permissions changed while editing, and once more between the check and the move.
- O5: each step made to fail, ssh ended before, during and after the write, and a killed writer. Each time a complete file, no candidate left, and the private copy there.
- O6: the backup equals the old file; two saves in the same second give two backups; the path is printed.
- O7: a store link, a link through a second link, and a read-only file: shown, no editor started.
- O8: oversized, forged and non-UTF-8 answers, control characters in paths and reasons, and a search for a marker from the config in the menu's JSON, logs, process arguments and stderr. The difference and the pager must show it.
- O9: `tests/docs.cjs`.
- O10: after the merge, on a host the owner names.
