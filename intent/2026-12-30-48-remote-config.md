---
status: approved
issue: 48
author: olafkfreund
---

# Intent: edit herdr's config on another machine

Heavy: it writes a file on another machine over ssh, and a mistake there can leave a
herdr that does not read its settings.

## Problem

- **The host view says "config issues", and stops there.** To mend it you log in, find the file, edit it with whatever editor that machine has, and check it yourself.
- **Doing it by hand has no safety net.** Nothing checks the file before it takes effect, keeps the old one, or notices that someone else changed it meanwhile.
- **On a NixOS machine the edit may be wrong altogether.** The file can be a link into `/nix/store`. You learn that from a failed save, not from a reason.

## Proposed outcome

- **O1.** From a host in the host view, one key opens that host's herdr `config.toml` in your own editor on this machine.
- **O2.** After you close the editor you see what would change and are asked, with Cancel selected. Without your yes nothing is written on the host.
- **O3.** A changed file is checked by the herdr on that host before it is put in place. One that herdr does not accept is never put in place.
- **O4.** If the file on the host changed while you were editing, it is left alone and you are told.
- **O5.** Whatever fails, also a lost connection, the host has the complete old file or the complete new one, and your edited copy is kept, with its path shown.
- **O6.** The file that was replaced stays on the host as a backup, and you are told where.
- **O7.** A file managed by NixOS or Home Manager is not edited. You are told so, and where the file comes from.
- **O8.** Text from the host is checked, limited and cleaned before it is shown. The content of the config is not written to a log or shown in the menu.
- **O9.** The key is in the README, in `AGENTS.md` and in the `?` sheet.
- **O10.** It works in the real menu, on a host you choose.

## Affected users and systems

- Everyone who uses the host view. The bar's dropdown and pin stay as they are.
- `~/.config/herdr/config.toml` on a host you pick: the first file the plugin writes on another machine.
- This machine: a private folder with the copy you edit.

## Constraints

- herdr's own `config.toml` only. No hc config, no other file, no NixOS rebuild.
- No herdr server is restarted, and no session or agent is touched.
- Nothing is installed on the host, and no option that accepts a new host key is set.
- Tests use a disposable ssh target and temporary folders only. No real host until the owner says so.

## Open questions

None. The owner settled the scope on 2026-12-30: herdr's config only, view-only for
managed files, no rebuilds.
