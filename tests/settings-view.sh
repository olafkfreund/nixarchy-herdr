#!/usr/bin/env bash
# Runs tests/settings-view.qml headless: the real Menu.qml with real keys and a
# real herdr-settings.json in a temporary HOME, one case per qs run. Needs qs and
# an installed omarchy-shell, so it runs locally, not in CI. The notification
# command is a fake that writes down what it was given.
# Usage: tests/settings-view.sh [screenshot directory]
set -euo pipefail
here=$(cd "$(dirname "$0")/.." && pwd)
shell=$(dirname "$(readlink -f "$(command -v omarchy-shell)")")/../shell
[[ -f $shell/shell.qml ]] || { echo "SKIP: no omarchy shell found"; exit 0; }
tmp=$(mktemp -d)
trap 'pkill -f "[s]leep 36\.$$" 2>/dev/null || true; chmod -R u+w "$tmp"; rm -rf "$tmp"' EXIT

replace() { # <sed pattern> <replacement>: exactly one line of the copied Menu.qml
  [[ $(grep -cE "$1" "$app/Menu.qml") == 1 ]] || { echo "FAIL: Menu.qml no longer has one line like: $1"; exit 1; }
  sed -i -E "s|$1|$2|" "$app/Menu.qml"
}
app=$tmp/shell
mkdir -p "$app/bin" "$tmp/bin"
for d in "$shell"/*/; do ln -s "$d" "$app/$(basename "$d")"; done
cp "$here"/{HerdrActions,HerdrModel,HerdrStore,ConfirmOverlay,Card,HostView,SettingsView,Menu}.qml "$here/qmldir" "$here/tests/settings-view.qml" "$app/"
for t in HerdrModel Card ConfirmOverlay HostView SettingsView Menu; do echo "$t 1.0 $t.qml"; done >> "$app/qmldir"
# A layer-shell window needs a Wayland desktop. A plain one stands in for it.
replace '^  PanelWindow \{$' '  FloatingWindow { implicitWidth: 1000; implicitHeight: 620'
replace '^    screen: root\.targetScreen$' ''
replace '^    anchors \{ top: true; bottom: true; left: true; right: true \}$' ''
for line in 'exclusionMode' 'WlrLayershell\.namespace' 'WlrLayershell\.layer' 'WlrLayershell\.keyboardFocus'; do
  replace "^    $line: .*\$" ''
done
cat > "$app/bin/herdr-sessions" <<'STUB'
#!/usr/bin/env bash
if [[ $* == list ]]; then echo >> "$TEST_DIR/polls"; cat "$TEST_DIR/list"; else exec sleep "36.$RUN_MARK"; fi
STUB
cat > "$tmp/bin/hc" <<'FAKE'
#!/usr/bin/env bash
echo '{"seq":1,"terminals":[]}'
exec sleep "36.$RUN_MARK"
FAKE
cat > "$tmp/bin/omarchy-notification-send" <<'FAKE'
#!/usr/bin/env bash
jq -nc '$ARGS.positional' --args -- "$@" >> "$TEST_DIR/sent"
FAKE
# Animations on, as on a desktop; without an answer the shell may count them as off.
printf '#!/bin/sh\necho "{\\"int\\":1,\\"set\\":true}"\n' > "$tmp/bin/hyprctl"
chmod +x "$tmp/bin/"* "$app/bin/herdr-sessions"

run() { # <case> <theme: dark|light> <text size>
  local dir="$tmp/run-$1-$2-$3" log
  log="$dir/qs.log"
  local config="$dir/home/.config/omarchy"
  mkdir -p "$config" "$dir/home/.cache/omarchy-herdr" "$dir/home/.local/state/omarchy/current/theme" "$dir/run" "$dir/store"
  chmod 700 "$dir/run"
  # The two themes tests/ui-contrast.cjs measures.
  if [[ $2 == light ]]; then
    printf 'foreground = "#263D40"\nbackground = "#EEE8DA"\naccent = "#795334"\nurgent = "#A3362B"\n'
  else
    printf 'foreground = "#e8dfc4"\nbackground = "#14282d"\naccent = "#d3ae78"\nurgent = "#e8806a"\n'
  fi > "$dir/home/.local/state/omarchy/current/theme/colors.toml"
  printf '%s\n' "$3" > "$dir/home/.cache/omarchy-herdr/text-scale"
  echo '{"ok":true,"error":"","sessions":[]}' > "$dir/list"
  : > "$dir/sent"; : > "$dir/polls"
  case $1 in
    broken) printf '{"notify": "blocked",}' > "$config/herdr-settings.json" ;;
    readonly) echo '{"notify":"blocked"}' > "$config/herdr-settings.json"; chmod 444 "$config/herdr-settings.json"; chmod 555 "$config" ;;
    unreadable) echo '{"notify":"blocked","x":1}' > "$config/herdr-settings.json"; chmod 200 "$config/herdr-settings.json" ;;
    link) echo '{"notify":"blocked"}' > "$dir/store/s.json"; chmod 444 "$dir/store/s.json"; chmod 555 "$dir/store"
      ln -s "$dir/store/s.json" "$config/herdr-settings.json" ;;
    kept) echo '{"other":{"keep":[1]},"notify":"blocked","refresh":"often"}' > "$config/herdr-settings.json" ;;
  esac
  env -u HYPRLAND_INSTANCE_SIGNATURE -u WAYLAND_DISPLAY RUN_MARK=$$ CASE=$1 SHOT="${shots:+$shots/settings-$1-$2-$3.png}" TEST_DIR=$dir \
    HOME=$dir/home XDG_STATE_HOME=$dir/home/.local/state XDG_CONFIG_HOME=$dir/home/.config XDG_CACHE_HOME=$dir/home/.cache XDG_RUNTIME_DIR=$dir/run \
    QT_QPA_PLATFORM=offscreen PATH="$tmp/bin:$PATH" \
    timeout 40 qs -p "$app/settings-view.qml" > "$log" 2>&1 || { cat "$log"; echo "FAIL: case $1 $2 $3"; return 1; }
  grep -ao 'PASS: .*' "$log" || { cat "$log"; echo "FAIL: case $1 said nothing"; return 1; }
  if grep -aE 'RangeError|TypeError|ReferenceError|Binding loop' "$log"; then echo "FAIL: case $1 logged an error"; return 1; fi
  case $1 in
    broken) [[ $(< "$config/herdr-settings.json") == '{"notify": "blocked",}' ]] ;;
    readonly) [[ $(< "$config/herdr-settings.json") == '{"notify":"blocked"}' ]] ;;
    unreadable) chmod 600 "$config/herdr-settings.json"; [[ $(< "$config/herdr-settings.json") == '{"notify":"blocked","x":1}' ]] ;;
    link) [[ -L $config/herdr-settings.json && $(< "$dir/store/s.json") == '{"notify":"blocked"}' ]] ;;
    kept) jq -e '. == {other: {keep: [1]}, notify: "all", refresh: "often"}' "$config/herdr-settings.json" >/dev/null ;;
  esac || { echo "FAIL: case $1 left the wrong file"; return 1; }
}

shots=${1-}
[[ -z $shots ]] || { mkdir -p "$shots"; shots=$(cd "$shots" && pwd); }
pids=()
for c in first kept broken unreadable readonly link alerts motion; do run "$c" dark 1.0 & pids+=($!); done
for size in 0.8 1.6; do run look light "$size" & pids+=($!); done
failed=0
for p in "${pids[@]}"; do wait "$p" || failed=1; done
exit "$failed"
