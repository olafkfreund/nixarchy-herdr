#!/usr/bin/env bash
# Takes the README's pictures again: docs/capture.sh [folder], assets/ by default.
# With assets/ it also writes the preview.png beside it, which the plugin
# marketplace shows; with another folder that goes in there too.
#
# The real menu is drawn off screen with real keys, in private folders, with the
# script's demo mode on. No session, host, setting or desktop is touched, and
# nothing of yours can be in a picture. Needs qs, ffmpeg, jq and an installed
# omarchy-shell.
set -euo pipefail
here=$(cd "$(dirname "$0")/.." && pwd)
out=$(realpath -m -- "${1:-$here/assets}")
for tool in qs ffmpeg ffprobe jq omarchy-shell; do
  command -v "$tool" >/dev/null || { echo "$tool is not installed" >&2; exit 1; }
done
omarchy=$(dirname "$(readlink -f "$(command -v omarchy-shell)")")/..
tmp=$(mktemp -d)
trap 'rm -rf -- "$tmp"' EXIT
fail() { echo "FAIL: $1" >&2; exit 1; }

# A layer-shell window needs a desktop, so the copy of the menu gets a plain one.
# It also reads an invented machine name. Each pattern must match one line.
app=$tmp/app
mkdir -p "$app/bin" "$tmp/bin" "$tmp/new"
for d in "$omarchy"/shell/*/; do ln -s "$d" "$app/$(basename "$d")"; done
cp "$here"/{HerdrActions,HerdrModel,HerdrStore,ConfirmOverlay,Card,HostView,Menu}.qml "$here/qmldir" "$here/docs/capture.qml" "$app/"
cp "$here/bin/herdr-sessions" "$app/bin/"
printf '%s 1.0 %s.qml\n' HerdrModel HerdrModel Card Card ConfirmOverlay ConfirmOverlay HostView HostView Menu Menu >> "$app/qmldir"
replace() {
  [[ $(grep -cE "$1" "$app/Menu.qml") == 1 ]] || fail "Menu.qml no longer has one line like: $1"
  sed -i -E "s|$1|$2|" "$app/Menu.qml"
}
replace '^  PanelWindow \{$' '  FloatingWindow { implicitWidth: 1280; implicitHeight: 1000'
replace '^    screen: root\.targetScreen$' ''
replace '^    anchors \{ top: true; bottom: true; left: true; right: true \}$' ''
replace '^    exclusionMode: .*$' ''
replace '^    WlrLayershell\.namespace: .*$' ''
replace '^    WlrLayershell\.layer: .*$' ''
replace '^    WlrLayershell\.keyboardFocus: .*$' ''
replace '^    path: "/etc/hostname"$' "    path: \"$tmp/hostname\""
echo desktop > "$tmp/hostname"

# Nothing here may reach a real program. The menu always starts `hc events`,
# and the shell's style asks hyprctl for gaps and corners; anything else is noted.
for name in ssh herdr hyprctl hc tailscale; do
  cat > "$tmp/bin/$name" <<FAKE
#!/usr/bin/env bash
if [[ "$name \$*" == "hc events --json" ]]; then echo '{"seq":1,"terminals":[]}'; exec sleep 60; fi
[[ "$name \$*" == "hyprctl -j --batch getoption "* && "\$*" != *dispatch* && "\$*" != *keyword* ]] ||
  echo "$name \$*" >> "$tmp/unexpected"
exit 1
FAKE
done
chmod +x "$tmp/bin/"*

shoot() { # <dark|light> <theme>
  local home=$tmp/$1 log=$tmp/$1.log
  mkdir -p "$home"/{config/omarchy,cache,run} "$home/state/omarchy/current/theme" "$home/.config" "$home/.local"
  chmod 700 "$home/run"
  # The shell reads the theme below HOME; the plugin follows the XDG folders.
  ln -s "$home/config/omarchy" "$home/.config/omarchy"
  ln -s "$home/state" "$home/.local/state"
  cp "$omarchy/themes/$2/colors.toml" "$home/state/omarchy/current/theme/"
  echo '{"hosts":["workstation","devbox","old-server"]}' > "$home/config/omarchy/herdr.json"
  local -a private=(env -u HYPRLAND_INSTANCE_SIGNATURE -u WAYLAND_DISPLAY -u DISPLAY HOME="$home"
    XDG_CONFIG_HOME="$home/config" XDG_STATE_HOME="$home/state" XDG_CACHE_HOME="$home/cache" XDG_RUNTIME_DIR="$home/run"
    PATH="$tmp/bin:$PATH")
  "${private[@]}" "$app/bin/herdr-sessions" demo on | jq -e '.demo == true' >/dev/null || return 1
  [[ -e $home/cache/omarchy-herdr/demo ]] || return 1
  "${private[@]}" KIND="$1" OUT="$tmp/new" QT_QPA_PLATFORM=offscreen QT_SCALE_FACTOR=2 \
    timeout 60 qs -p "$app/capture.qml" > "$log" 2>&1 || { cat "$log" >&2; return 1; }
  # Any warning fails, but for the two that a window off screen always gives and
  # two of the list's own, while its rows load; the sizes below catch a wrong layout.
  if sed 's/\x1b\[[0-9;]*m//g' "$log" | grep -aE '^ *(WARN|ERROR|FATAL)' | grep -avE \
      'HYPRLAND_INSTANCE_SIGNATURE is unset|does not support setting window masks|@Card\.qml\[[0-9:]*\]: Binding loop detected for property "(interactive|height)"' >&2
  then return 1; fi
}
shoot dark tokyo-night & dark=$!
shoot light catppuccin-latte & light=$!
wait "$dark" || { wait "$light" || true; fail "the dark pictures"; }
wait "$light" || fail "the light pictures"
[[ ! -e $tmp/unexpected ]] || { cat "$tmp/unexpected" >&2; fail "a program was called that should not be"; }

cd "$tmp/new"
ff() { ffmpeg -nostdin -v error -y "$@"; }
size() { ffprobe -v error -select_streams v:0 -show_entries stream=width,height -of csv=p=0 "$1"; }
ff -i menu.png -vf 'format=rgb24,scale=1440:820:force_original_aspect_ratio=decrease:flags=lanczos,pad=1600:900:(ow-iw)/2:(oh-ih)/2:0x0e0e14' -frames:v 1 preview.png

# The menu grows and shrinks, so every frame goes on one canvas, at the top.
height=0
for f in frame-*.png; do h=$(size "$f"); h=${h#*,}; (( h <= height )) || height=$h; done
while read -r name seconds; do printf "file '%s'\nduration %s\n" "$name" "$seconds"; done < frames > list
# ffmpeg gives the last picture the time it likes, so it comes twice and is cut.
sed -n '$p' frames | while read -r name _; do printf "file '%s'\n" "$name"; done >> list
total=$(awk '{ s += $2 } END { print s }' frames)
while read -r name _; do
  ff -i "$name" -vf "format=rgb24,pad=iw+80:$((height + 80)):40:40:0x0e0e14,scale=1200:-2:flags=lanczos" -frames:v 1 "canvas-$name"
done < frames
sed -i "s/^file 'frame/file 'canvas-frame/" list
ff -f concat -safe 0 -i list -filter_complex '[0:v]fps=10,split[a][b];[a]palettegen=stats_mode=full[p];[b][p]paletteuse=dither=none:diff_mode=rectangle' -t "$total" -loop 0 menu.gif

# All of it, of the right size, and an animation that moves; or nothing.
# The heights follow the layout: after a wanted change, look and correct them.
while read -r f want; do
  s=$(size "$f.png") || fail "$f.png is missing"
  [[ $s == "$want" ]] || fail "$f.png is $s, not $want"
done <<'SIZES'
menu 1520,1210
filter 1520,634
peek 1520,1522
hosts 1520,634
menu-light 1520,1210
hosts-light 1520,634
SIZES
[[ $(size preview.png) == 1600,900 ]] || fail "preview.png has the wrong size"
seconds=$(ffprobe -v error -show_entries format=duration -of csv=p=0 menu.gif)
awk -v s="$seconds" 'BEGIN { exit !(s >= 12 && s <= 18) }' || fail "the animation takes $seconds seconds"
(( $(stat -c %s menu.gif) <= 3 * 1024 * 1024 )) || fail "menu.gif is over 3 MB"
scenes=$(ffmpeg -nostdin -v error -i menu.gif -f framemd5 - | awk -F, '!/^#/ && !seen[$NF]++' | wc -l)
(( scenes >= 6 )) || fail "the animation has only $scenes different pictures"

mkdir -p "$out"
cp menu.png filter.png peek.png hosts.png menu-light.png hosts-light.png menu.gif "$out/"
if [[ $out == "$here/assets" ]]; then cp preview.png "$here/preview.png"; else cp preview.png "$out/"; fi
echo "done: $out (animation: $seconds s, $(stat -c %s menu.gif) bytes, $scenes pictures)"
