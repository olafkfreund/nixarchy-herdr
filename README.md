<p align="center"><img src="assets/herdr-logo.svg" alt="herdr logo" width="96" /></p>

# Herdr for Nixarchy

Your [herdr](https://herdr.dev) sessions and the coding agents inside them, on
a keybind, in the Omarchy shell. Across machines, not just this one.

[![The menu: reading what an agent asks, jumping to the next agent that needs you, filtering the list, and the page of hosts](assets/menu.gif)](https://github.com/olafkfreund/nixarchy-herdr/releases/download/v2.0.2/herdr-showcase.mp4)

[Download the video](https://github.com/olafkfreund/nixarchy-herdr/releases/download/v2.0.2/herdr-showcase.mp4) (43 seconds, 3.5 MB, no sound, invented data).

- **One key** opens a menu of every session and agent, here and on the hosts you
  list, and lands you on an agent's pane without starting a new session. It is
  `SUPER + ALT + H` on nixarchy, and `SUPER + SHIFT + H` if you follow the
  [install steps](#installing-it) on plain Omarchy.
- **`Tab`** goes to the next agent that needs you, and **`v`** shows what it said
  without going there.
- **`/`** filters the list, and **`m`** manages your hosts.
- **`n`** creates a session, locally or on another host.
- **`a`** sends a short prompt to an agent and shows its answer, without
  leaving what you are doing.
- **The bar icon** keeps the count and the attention colours of the original
  widget.

Built on [jankeesvw/omarchy-herdr](https://github.com/jankeesvw/omarchy-herdr)
(MIT), which is where the bar widget, its states and its pinned panel come
from. Tab names on agent rows and theme colours come from its PRs
[#9](https://github.com/jankeesvw/omarchy-herdr/pull/9) and
[#10](https://github.com/jankeesvw/omarchy-herdr/pull/10). The herdr logo is from [herdrdev/herdr](https://github.com/herdrdev/herdr)
(Apache-2.0, see [assets/LICENSE-herdr](assets/LICENSE-herdr)) and is used to
identify herdr.

Herdr runs one server per named session. They are easy to start and they never
stop by themselves, because closing a window detaches rather than ends the
session. So they pile up unseen, on more than one machine.

## What's new

- **2.0.2** The menu and the bar widget work on Omarchy 4.6.3 again. Since the new look they
  only loaded on its edge version, and so did notifications (2.0.1).
- **2.0** `e` on a host opens its herdr config in your own editor, on this machine. You see
  what would change and are asked. The herdr on that host checks the file before it is put
  in place, and the old one is kept.
- **1.11** `,` opens a settings page. It can turn on desktop notifications for an agent that
  needs you, or also for one that is done; set how often this machine is asked; and stop
  the blinking dot. Notifications are off until you turn them on.
- **1.10** Your hosts have a page: `m` shows each one's herdr version and whether its
  config is valid, and adds or removes hosts. It suggests machines from your ssh config,
  Tailscale, herdr and hc.
- **1.9** `v` shows the last 40 lines of an agent's terminal, on any machine. It only
  reads: a finished agent stays marked as finished.
- **1.8** `/` filters the list by host, project, title or status. `Tab` goes to the next
  agent that needs you.
- **1.7** Every state has a shape as well as a colour, a refresh no longer moves the list
  under you, and a host that does not answer has a line of its own with the reason.

## The menu

![The menu, listing sessions here and on a workstation, with two agents that need you](assets/menu.png)

Its key ([see below](#opening)) opens it on the screen you are working on, and the same
key or `Esc` closes it. Its text and width follow your theme's font size
and the monitor's scale, like the rest of the desktop, and it stays below the
bar. It lists this machine's sessions first, then each
host in `~/.config/omarchy/herdr.json`, with every remote row named
`host · session`. Under the title, every host that answered is named with its
state: `●` running, `○` nothing running, `…` checking. A host that did not
answer has its own line, `✕` and why: login refused, host key not accepted,
name not found, timed out, unreachable, or an unexpected answer. After three
such lines the rest are counted. It also says
when herdr is not installed there, and names a mistake in `herdr.json`; the
valid hosts in that file still work. An empty list says why it is empty. A server
whose agents could not be read says `unreadable`, and a second action
started while one runs says `busy: … is still running`.

Every key is listed under [Keybindings](#keybindings).

**Landing on an agent** focuses its pane inside the server and then the window
already showing that session. A new window opens only when none shows it: a
local `herdr --session`, or `herdr --remote host --session` for another
machine.

**Prompting** goes to the agent that was under the cursor when you pressed
`a`. An agent that is working, waiting on a question, or unreadable asks
before the text is sent, because it would arrive in the middle of what the
agent is doing. The answer appears under the line: the last 40 lines of the
agent's output, indentation kept, in a box that scrolls. While it waits, the
line reads "waiting N s · Esc cancels". The text crosses the panel and
ssh on stdin, but it is an argument to `herdr agent prompt`, so a local
process list shows it while the prompt waits.

**Your hosts** have a page of their own: press `m` to see how each one is, and to
add or remove one ([below](#your-hosts-after-m)).

**Other hosts** are polled only while the menu is open, over ssh, and a host
that does not answer never delays the rest. Nothing is installed on them.

Every bar and the menu share one collection: one `hc events` subscription and
one poll, however many monitors you have. Each keeps its own cursor and scope.

## Keybindings

### Opening

| Key | Does |
| --- | --- |
| `SUPER + ALT + H` on nixarchy, `SUPER + SHIFT + H` from the [install steps](#installing-it) | Open the menu on the screen you are using; press again to close |
| Click the bar icon | Open the dropdown panel (this machine's sessions only) |
| Middle-click the bar icon | Refresh the bar counts |

### In the menu and the dropdown panel

| Key | Does |
| --- | --- |
| `↓` / `j` | Next row |
| `↑` / `k` | Previous row |
| `Tab` / `Shift+Tab` | Next or previous agent that needs you: blocked first, then errors, then finished |
| `/` | Filter the list (see below) |
| `Enter` / `Space` | Jump to the agent, open the session, or start a stopped one |
| `o` | Open the session under the cursor; on a desktop-app agent, go to that agent |
| `x` or `K` | Destroy what the row allows: kill a running session's server, delete a stopped session, or end a desktop-app agent and its sub-agents; asks first, with Cancel selected |
| `i` | Interrupt the desktop-app agent under the cursor |
| `w` | Why the agent under the cursor is in its state (`herdr agent explain`); press again to hide. Classic herdr agents only |
| `v` | Show the last 40 lines of the agent's output (see below); press again to read them again |
| `+` / `=`, `-`, `0` | Text bigger, smaller, reset (not while typing in an input line) |
| `Ctrl` + `=` / `-` / `0` | The same, also while typing in an input line |
| `?` | Close, then show the key sheet |
| `r` | Refresh |
| `Esc` | Close the output shown by `v`, then clear the filter, then close |

Menu only:

| Key | Does |
| --- | --- |
| `n` | New session on the host under the cursor: `name` or `name /absolute/dir` |
| `a` | Prompt the agent under the cursor |
| `m` | Your hosts: see how they are, add and remove them (see below) |
| `,` | Settings: notifications, refresh and motion (see below) |

Dropdown panel only:

| Key | Does |
| --- | --- |
| `p` | Pin the panel to the desktop, or unpin it |

### Reading an agent's output (after `v`)

![An agent's last lines below its row: it asks whether to run a migration](assets/peek.png)

The end of the agent's terminal appears below its row, with the time it was read. It
only reads: nothing is sent to the agent, and a finished agent stays marked as finished,
which going to it would end. It is read again only when you press `v` again.

`PageUp`, `PageDown` and the mouse wheel scroll. Moving to another row or `Esc` closes it.
On a pinned panel, remember that others can see it in a screen share.

### Your hosts (after `m`)

![The page of hosts: one is fine, one has an issue in its config, one refuses the login, and two are suggestions](assets/hosts.png)

Your hosts come first, each with its herdr version and whether its herdr config is valid,
or why it did not answer. Below them are machines you could add, from your `~/.ssh/config`,
Tailscale, `herdr machine list` and `hc machine ls`. A suggested machine is contacted only
when you test it, or after you add it.

| Key | Does |
| --- | --- |
| `↓` / `j`, `↑` / `k` | Next or previous line |
| `Enter` | Add the suggestion, or test the host again |
| `t` | Test the selected machine |
| `e` | Edit that host's herdr config in a terminal ([below](#editing-a-hosts-herdr-config-after-e)) |
| `n` | Type a name to add |
| `x` | Remove the host from your list; asks first, and changes nothing on that machine |
| `r` | Look for suggestions and test your hosts again |
| `Esc` | Back to the sessions |

If it says **ssh login refused** or **host key not accepted**, run `ssh <name>` once in a
terminal: the menu cannot answer ssh's questions, and it never accepts a new host key on
its own. If your ssh config accepts new keys by itself, that applies here too.

### Editing a host's herdr config (after `e`)

`e` on a host in the list opens a terminal with a copy of that host's `config.toml` in
`$VISUAL`, `$EDITOR`, `nano` or `vi`. After you close the editor you see the difference and
are asked. Enter means no.

- The herdr on that host checks the new file first. If it finds anything wrong, nothing is
  saved, and you can edit again.
- The old file stays beside the new one, with its name and `.bak-<time>` after it, such as
  `config.toml.bak-20261231T080000Z`. If the config is a link, that is beside the file it
  leads to. The terminal says where. Backups are not cleaned up for you.
- If the file changed on the host while you were editing, it is left alone.
- Unless it was saved, your copy is kept, and the terminal says where.
- A herdr that is running there reads the new file after `herdr server reload-config`. That
  is not done for you, and nothing is restarted.
- A config managed by NixOS or Home Manager can be looked at, not edited. Change it in that
  machine's configuration.

The host needs `flock`, `sha256sum`, `base64` and `iconv` besides `bash`, `jq` and `herdr`.
Permissions and the group are kept; access lists and extra attributes are not. If another program on the
host saves the file at the same moment as you, one of the two changes is lost.

### Settings (after `,`)

![The settings page: notifications off, refresh normal, motion as on the desktop](assets/settings.png)

| Key | Does |
| --- | --- |
| `↓` / `j`, `↑` / `k` | Next or previous setting |
| `→` / `l`, `Enter`, `Space` | Next value; a click does the same |
| `←` / `h` | Previous value |
| `Esc`, `,` | Back to the sessions |

The settings are in `~/.config/omarchy/herdr-settings.json`, and an edit there applies at once:

| Setting | Values, the default first |
| --- | --- |
| `notify` | `off`; `blocked`: an agent waits for an answer; `all`: also when one is done |
| `refresh` | `normal`: this machine is asked every 5 seconds, or 20 when no agent is busy; `slow`: 15 and 60; `fast`: 2 and 10. While the menu or panel is open it is always 3 |
| `motion` | `system`: the dot of an agent that just changed blinks, unless animations are off on your desktop; `off`: it never does |

**Notifications** are about agents on this machine only, because other machines are asked
only while the menu is open. They need the widget in the bar. One change gives one
notification, and what already waits when the shell starts gives none. An agent in a brand
new session that asks before the first look gives none either. A notification shows the
agent's title, so think of screen shares. Do Not Disturb holds them back.

herdr can send notifications too (`delivery` under `[ui.toast]` in its config). With both
on you get two.

### Filtering (after `/`)

![The list filtered by "api", which also says that two hidden agents need you](assets/filter.png)

Type words in any order. A row stays when every word occurs in its host, session,
project, workspace, tab, title or status: `razer billing`, `needs you`, `stopped`.

| Key | Does |
| --- | --- |
| `↑` / `↓`, `Tab` / `Shift+Tab` | Move in the list while you type |
| `Enter` | Back to the list with the filter on, so every other key works on what is left |
| `/` | Back to the line |
| `Esc` | Close the output shown by `v`, or clear the filter |

The line says how many rows are left and how many agents that need you are hidden.
On a small card that is short: `2/9 ▲1`. When a refresh takes the selected row out of
the filter nothing is selected until you move, so no key can hit the row that took
its place. Closing the menu or panel clears the filter.

### In the input line (after `n` or `a`)

| Key | Does |
| --- | --- |
| `Enter` | Create the session, or send the prompt; the answer shows below |
| `Esc` | Close the line, and stop waiting on a prompt that is still running |

### In a confirm dialog (kill, delete, or prompting a busy agent)

| Key | Does |
| --- | --- |
| `←` / `→` | Choose between Cancel and Kill, Delete or Send |
| `↑` `↓` `PgUp` `PgDn` | Scroll a long question |
| `Enter` | Confirm the highlighted choice; it opens on Cancel, and a resting pointer never changes it |
| `Esc` | Cancel |

The mouse selects a row when it moves, not when the list moves under it.

Kill is `K`, not `k`: Omarchy's shared key handler takes lowercase `k` as
"up" before the menu sees it. `x` does the same job as `K` on every row.

### Text size

`+`, `-` and `0` (or `Ctrl` with them) make the text bigger, smaller or back to
normal, from 0.8 to 1.6 times in steps of 0.1. The bar, the panel and the menu
share one size, kept in `~/.cache/omarchy-herdr/text-scale`. The card widths
follow it. The bar badge does not scale.

### In Omarchy's menus

The menu's key appears in Omarchy's **Keybindings** menu, with its description. The keys above only exist while the menu
has the keyboard, so they are not Hyprland bindings, and binding them would
take those letters from every window. Instead, `bin/herdr-menu-keys` shows
them as a searchable sheet, the way Omarchy's **Learn → Herdr** and
**Learn → Tmux** sheets work. Add it to the Learn menu in
`~/.config/omarchy/extensions/omarchy-menu.jsonc`, next to any rows already
there:

```jsonc
"learn.herdr-plugin-keybindings": {
  "icon": "",
  "label": "Herdr plugin",
  "action": "~/.config/omarchy/plugins/nixarchy.herdr/bin/herdr-menu-keys"
}
```

`bin/herdr-menu-keys --print` prints the same list in a terminal.

## Desktop app (herdr-core)

Agents run by the herdr desktop app (herdr-core, through `hc`) show up too.

- **One row per space**, subtitled "desktop app", with its agents inside.
- **Done and seen** follow the app window's attention: a finished agent you
  have already looked at reads as idle.
- **`i`** interrupts the agent. **`K`** ends it, and the confirmation names
  every sub-agent that ends with it. If there are more than it showed, for
  example in a tree deeper than 16 levels, nothing is ended and it asks again
  with all of them.
- It never closes a space or stops the core.
- **Remote agents** come from `hc machine ls`, in the menu only.
- **Machines with only `hc`** (no herdr sessions) work.
- **"not live"** shows on a row, and its actions are refused, when herdr-core
  cannot be reached or its machine is not connected.

When the app reports a broken config file (an invalid layout, `keys.json`,
`settings.json`, `programs.json` or mod; see `herdr-app status`), the card and
the menu show it on its own line, and the tooltip counts it. The badge does not
change: it is not an agent waiting on you. The app keeps the last good version
meanwhile, and `ctrl-alt-shift-escape` in the app puts a broken layout and
`keys.json` aside and goes back to the default layout.

When a read of the app's state fails, the bar badge shows a failure mark
instead of going quiet (never green, and not when `hc` is missing); the
plugin retries twice before it waits for the next event. An agent in the
`error` state counts as blocked. A finished agent reads as done while its
turn is newer than its `herdr.seen` label, and as idle once you have seen that
turn. When the label is absent, the app window's attention decides, as above.

## What it shows

The bar badge sits in the bottom-right corner of the icon. Its number is how
many agents need you: those waiting on an answer plus those that finished
unseen, with `!` after it while the desktop app is marked. It turns red when an
agent is blocked (or the data is stale), green when work finished while you
were looking elsewhere, and amber while something is still running. Its corners
are square when an agent is blocked or the data is stale, and round otherwise,
so the shape says it without the colour. With nothing
needed it is a small dot in the state colour, and `!` alone means the data is
stale. When every agent is idle the badge goes away and the icon stands on its
own. Hover the icon for every part: servers, agents, waiting on you, finished,
working, and any error.

Each row in the panel is one session:

- its name, in the strong weight when a window is already showing it
- the projects open inside it, taken from the workspace labels
- how many agents it holds, and what the most urgent of them is up to
- what every one of those agents is doing, from its terminal title, with its
  own status mark beside it. The line above the title names where it sits: its
  workspace, then its tab if you gave the tab a name. All of them, however many and wherever herdr keeps
  them: a pane in a second tab counts the same as one sitting in front of you.
  Each of those lines is its own way in
- a mark in the session's colour, taking the state of its loudest agent, or `–`
  when its server is stopped

## The states

Herdr classifies every agent, and two of those states are the reason to look
at all:

| | | | |
|---|---|---|---|
| **needs you** | `▲` | red | herdr recognised an approval or a question on screen: that agent is waiting on an answer |
| **done** | `✓` | green | it finished work you have not seen yet. Focusing the tab turns it back into plain idle |
| working | `●` | accent | busy |
| idle | `○` | grey | ready for input, and already seen |
| error | `✕` | red | the agent stopped on an error |
| unknown | `?` | grey | a state this version does not know |

Every agent line carries its state as a word, right-aligned in a line down
the edge of the panel, so what the herd is doing is a single glance rather than
a scan. The agents inside a session are ordered by that state rather than by
where they happen to sit - what wants an answer first, then what finished
unseen, then what is busy, then what is only waiting for you to type. That is
herdr's own attention queue, the order its agent panel takes when
`agent_panel_sort = "priority"`. `idle` is written as **ready**, because it is the ordinary resting
state and "idle" reads like a fault.

Both **needs you** and **done** are written in the strong weight and in colour, along with the title beside them, and their whole row is washed in that colour: red for a question, green for work that finished. **working** and **ready** stay quiet, because a panel where every line is coloured is a panel where colour means nothing. A mark is something you have to be looking at; a row of colour is something you catch out of the corner of your eye, which is how a pinned panel is read at all. The badge in the bar takes the same colour, so a herd that wants something says so with the panel closed.

Waiting beats finished beats busy, wherever a session has to be summed up in
one colour.

## Theme colours

A theme can set the done and working colours in its `shell.toml`:

```toml
[herdr]
done = "#006800"
working = "#6f5500"
```

Those two are Modus Operandi's. `done` colours the finished labels, marks, row
washes and the count badge; `working` colours the working labels, marks and the
count badge. Both follow a theme switch. Pick colours that stay readable on the
panel background and behind the badge's number.

Without them, the colours stay as they were: green for done, amber for the
working badge, and the theme's accent for working labels and marks. Blocked
keeps the theme's urgent colour either way. The same entries in
`~/.config/omarchy/shell.toml` override whichever theme is selected.

## What it does

- **Click a row** (or `Enter`, or `o`) to open that session. A session shows at
  most one window, because two windows on one session mirror each other, so
  this focuses the window it already has, wherever it is, and only opens a new
  one when there is none. Without a window one is started in the desktop's
  default terminal (`xdg-terminal-exec`), or foot without it. A terminal
  that runs all its windows in one process, like ghostty or footclient, cannot
  say which of them holds the session, so there "open" starts a new window
  rather than guessing. The window launch is checked for 0.3 s, which catches a
  terminal that exits at once, but only the first process of the launch chain.
  The terminal gets the umask the panel was started with, which holds for
  uwsm's default scope launch but not when `UWSM_APP_UNIT_TYPE=service`.
- **Click one of the agent lines** to land on that agent rather than on
  whatever the session was last showing: its pane is focused inside the server
  first, then the window comes up. That also marks a finished agent as seen, so
  clicking the line that says **done** is what clears it.
- **The skull** (or `x` or `K`) ends that server, and is the only way it is ended from
  here. It asks first, and the dialog opens on **Cancel** rather than on the
  confirming side: a dialog that destroys something on a reflexive Enter is
  worse than no dialog, because it trains the reflex. Kill and delete stop to
  ask; opening and focusing do not, because they are recoverable or trivial
  and these two are not. `herdr session stop` asks over herdr's own socket, so a server too
  wedged to read that socket never hears the request and the button looks
  broken at exactly the moment you needed it. This signals the process instead:
  TERM first, and KILL a second later if that was not enough. The shared
  session is killed like any other, because it wedges like any other.
- **The bin** (or `x`) throws away a session that is already stopped - the
  directory and the state herdr kept in it - which is what clears it out of the
  list for good. It takes the same slot as the skull, because a session is
  never both running and stopped. It asks first, like the skull: the two share
  that slot, so a reflexive Enter lands on whichever the row happens to offer,
  and what herdr kept for the session does not come back. The shared session is
  herdr's own and is never deleted from here.
- **`r`** refreshes, and so does a middle click on the bar button.
- **`a`** and **`n`** do nothing in the bar panel; they belong to the menu.
- **The pin** (or `p`) takes the panel out of the bar and leaves it on the
  desktop. See below.

`K` rather than upstream's `k`, and `x` now works: Omarchy's shared key handler
takes `k` as "up" and turns `x` into its own delete signal before a panel sees
either, so the original shortcuts never fired.

A row marked **stopped** is a session whose server is not running. The session
itself still exists on disk, under `~/.config/herdr/sessions/<name>/`, which is
why it stays in the list: clicking it starts that server back up, and the bin
throws the session away for good. There is nothing to kill there, so the skull
gives way to the bin.

What survives the server is the layout - herdr keeps it in `session.json` - so
a stopped row still names the workspaces it was holding and the directories
they were opened in, the same names a running session shows. That is the
difference between a session worth starting back up and a name left over from
an afternoon, and it is not something the word "stopped" can tell you. A row
that saved nothing worth naming says **nothing saved**.

The list refreshes every three seconds while the panel is open. Closed, it
refreshes every five seconds while an agent is working or waiting on you,
and every twenty seconds otherwise, unless you [set it otherwise](#settings-after-).

## Pinning it

A dropdown is something you open to answer a question and close again. A herd you are running is something you glance at all afternoon, and a panel that shuts the moment you touch anything else cannot be glanced at. So the panel can come loose: click the pin in its header, or press `p`, and the same card carries on as a window of its own, on every workspace, above whatever you are working in, and still one click away from any agent in it.

- **Drag it by the six dots** in the header. Only that strip moves it. The rest of the card is rows and buttons, and those were click targets before the pin existed.
- **Resize it from the corner**, bottom right. A height you set is a height the list lives inside from then on, so the panel keeps the shape you gave it and scrolls rather than growing and shrinking every time an agent turns up or finishes.
- **It remembers where you put it.** Unpinning puts the card back under the bar button; pinning again brings it back to the same place at the same size, because that spot was a decision about your own desktop and re-deciding it on every pin is the panel forgetting something you told it. The first time, with nothing to remember, it opens in the bottom left corner, clear of the bar.
- **The bar button still shows and hides it**, and `Escape` hides it too. Neither of those unpins: only the pin does that.
- **It wears the accent border only while it has the keyboard**, the way every other window on the desktop does. A card that says "focused" all day is saying nothing at all, in the loudest colour the theme has.
- **A pin belongs to one screen.** Every monitor's bar carries its own copy of this widget, so the pinned card appears on the screen you pinned it from and nowhere else.

Position, size and screen are kept in this widget's own entry in `~/.config/omarchy/shell.json`, the same entry the bar's settings screen reads, so there is no config file of its own to keep track of:

```json
{ "id": "nixarchy.herdr", "pinned": true, "pinScreen": "DP-3", "pinX": 54, "pinY": 1404, "pinW": 420, "pinH": 240 }
```

## Screenshots

It follows the theme, so it reads the same on a light one:

![The menu on a light theme, with every status colour still legible](assets/menu-light.png)

![The page of hosts on a light theme](assets/hosts-light.png)

`docs/capture.sh` takes all of these again. It draws the real menu off screen, with
invented data and in temporary folders, so it touches no session, host or setting of yours.

For a picture of your own desktop, the data script has a demo mode, so it never carries
real project names or agent titles:

```bash
bin/herdr-sessions demo on
# ... take the screenshot ...
bin/herdr-sessions demo off
```

Every write is a no-op while it is on, so a click during a shoot cannot kill a
real server. Demo mode needs only `jq`, so it also works on a machine with only
herdr-core, or with neither.

## Installing it

**On nixarchy, it is already installed and on.** nixarchy ships this plugin,
pinned in its flake, and links it into `~/.config/omarchy/plugins/nixarchy.herdr`
on every rebuild. Updating nixarchy is how you update the plugin. Do not clone
it there as well: nixarchy never replaces a real directory at a plugin's id, so
a clone quietly stays on its commit forever, while every rebuild says only
"is your own directory, not replacing it". If you have one from before, move it
out of the way and re-run home-manager:

```bash
mv ~/.config/omarchy/plugins/nixarchy.herdr ~/nixarchy.herdr.clone
sudo systemctl restart home-manager-$USER.service
```

**On Omarchy without nixarchy**, clone it into the plugin directory:

```bash
git clone https://github.com/olafkfreund/nixarchy-herdr ~/.config/omarchy/plugins/nixarchy.herdr
omarchy plugin enable nixarchy.herdr
omarchy bar move nixarchy.herdr --section right
```

`omarchy plugin add <git-url>` works as well. If `jankeesvw.herdr` is
installed, disable it: both put an icon in the bar.

Add the keybind to `~/.config/hypr/bindings.lua` and reload Hyprland:

```lua
o.bind("SUPER + SHIFT + H", "Herdr sessions menu", "omarchy-shell shell toggle nixarchy.herdr '{}'")
```

```bash
hyprctl reload
```

Add your other machines with `m` in the menu. They are kept in
`~/.config/omarchy/herdr.json`, by the names your `~/.ssh/config` knows them as, and you
can edit that file yourself as well:

```json
{ "hosts": ["razer"] }
```

The file is watched, so an edit applies while the menu is open. No file means this machine
only. The menu changes only `hosts` in it and keeps everything else, but the layout of the
file can change, and of two settings with the same name only the last stays. It leaves the
file alone, and says why, when it is empty, not valid, read-only or managed by NixOS.

**This machine** needs `herdr`, `jq`, `hyprctl`, `xdg-terminal-exec` (or
`foot`) and `ss` from iproute2, which the kill button uses to find
a session's server.

**Each remote host** needs `bash`, `jq` and `herdr` on the ssh user's `PATH`,
plus `ss`, `grep`, `awk` and a readable `/proc` for the kill button, and a key
that logs in without a prompt: every call uses `BatchMode=yes`. The
data script is piped to the host on each call, so nothing is installed there,
and one shared connection keeps polling to a handshake a minute. The collector
there ends by itself within 6 s, even if the connection drops.

## Removing it

On nixarchy, turn it off in Setup > Plugins, and it stays off. To stop nixarchy
installing it at all, set `programs.nixarchy.defaultPlugins.herdr = false;` and
rebuild. `omarchy plugin remove` would only last until the next rebuild.

On Omarchy without nixarchy:

```bash
omarchy plugin disable nixarchy.herdr
omarchy plugin remove nixarchy.herdr
```

Then delete the `SUPER + SHIFT + H` line from `~/.config/hypr/bindings.lua`,
run `hyprctl reload`, and remove `~/.config/omarchy/herdr.json` if you made one.

Nothing is kept after a refresh: every value on screen is read from herdr at
the moment it is drawn. While a list is being built, the snapshots sit briefly
in a private (mode 700) directory under `$XDG_RUNTIME_DIR` (or `/tmp`), which is removed
when the refresh ends, locally or on another host. No prompt or reply is stored.

It can create these under `~/.cache/omarchy-herdr`. The demo flag
exists only if you turned demo mode on, `text-scale` holds the text size
once you change it, and `hosts.lock` is empty and keeps two changes to your host
list apart; `config.lock` does the same on a host whose herdr config you edited. None of these
holds anything about you. `config/` does: it has the copies of hosts' herdr configs that you
edited and did not save. Look there before you delete it. All of them outlive the plugin:

```bash
rm -rf ~/.cache/omarchy-herdr
```

Your herdr sessions are untouched by removing the plugin - they live in
`~/.config/herdr/` and are herdr's, not this plugin's.

## License

MIT. Copyright (c) 2026 Jankees van Woezik and (c) 2026 olafkfreund; see
[LICENSE](LICENSE). The herdr logo in `assets/herdr-logo.svg` and
`assets/herdr-mark.svg` is from herdrdev/herdr under Apache-2.0; see
[assets/LICENSE-herdr](assets/LICENSE-herdr). The logo is unchanged; the mark
is the same drawing in white, cropped, without the background.
