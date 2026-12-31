#!/usr/bin/env bash
# Runs tests/host-view.qml headless: the real Menu.qml and HostView.qml with
# real keys, one case per qs run. Needs qs and an installed omarchy-shell, so it
# runs locally, not in CI. Health and suggestions are fakes; a change goes to the
# real script and a real herdr.json, in a temporary HOME. No host is contacted.
# Usage: tests/host-view.sh [screenshot directory]
set -euo pipefail
here=$(cd "$(dirname "$0")/.." && pwd)
shell=$(dirname "$(readlink -f "$(command -v omarchy-shell)")")/../shell
[[ -f $shell/shell.qml ]] || { echo "SKIP: no omarchy shell found"; exit 0; }
tmp=$(mktemp -d)
trap 'pkill -f "[s]leep 35\.$$" 2>/dev/null || true; rm -rf "$tmp"' EXIT

# replace <file> <sed pattern> <replacement>: exactly one line, or the test is out of date.
replace() {
  [[ $(grep -cE "$2" "$1") == 1 ]] || { echo "FAIL: $(basename "$1") no longer has one line like: $2"; exit 1; }
  sed -i -E "s|$2|$3|" "$1"
}
for kind in shell nowatch; do
  dir=$tmp/$kind
  mkdir -p "$dir/bin"
  for d in "$shell"/*/; do ln -s "$d" "$dir/$(basename "$d")"; done
  cp "$here"/{HerdrActions,HerdrModel,HerdrStore,ConfirmOverlay,Card,HostView,SettingsView,Menu}.qml "$here/qmldir" "$here/tests/host-view.qml" "$dir/"
  printf '%s\n' "HerdrModel 1.0 HerdrModel.qml" "Card 1.0 Card.qml" "ConfirmOverlay 1.0 ConfirmOverlay.qml" \
    "HostView 1.0 HostView.qml" "SettingsView 1.0 SettingsView.qml" "Menu 1.0 Menu.qml" >> "$dir/qmldir"
  # A layer-shell window needs a Wayland desktop. A plain one stands in for it.
  replace "$dir/Menu.qml" '^  PanelWindow \{$' '  FloatingWindow { implicitWidth: 1000; implicitHeight: 620'
  replace "$dir/Menu.qml" '^    screen: root\.targetScreen$' ''
  replace "$dir/Menu.qml" '^    anchors \{ top: true; bottom: true; left: true; right: true \}$' ''
  replace "$dir/Menu.qml" '^    exclusionMode: .*$' ''
  replace "$dir/Menu.qml" '^    WlrLayershell\.namespace: .*$' ''
  replace "$dir/Menu.qml" '^    WlrLayershell\.layer: .*$' ''
  replace "$dir/Menu.qml" '^    WlrLayershell\.keyboardFocus: .*$' ''
  cat > "$dir/bin/herdr-sessions" <<'STUB'
#!/usr/bin/env bash
hold() { trap 'echo "ended $1" >> "$TEST_DIR/ended"; exit 143' TERM; while [[ -e $TEST_DIR/hold-$2 ]]; do sleep 0.05; done; }
case "$*" in
  hosts-suggest)
    echo "$*" >> "$TEST_DIR/calls"; hold suggest suggest
    cat "$TEST_DIR/suggest" ;;
  "--host "*" health")
    echo "$*" >> "$TEST_DIR/calls"; hold "$2" health
    if [[ -e $TEST_DIR/health-$2 ]]; then cat "$TEST_DIR/health-$2"
    else echo '{"ok":true,"version":"0.9.5","config":"ok","note":""}'; fi ;;
  "--host "*" config-open "*)
    echo "$*" >> "$TEST_DIR/calls"
    if [[ -e $TEST_DIR/no-terminal ]]; then echo '{"ok":false,"error":"no terminal available"}'; else echo '{"ok":true}'; fi ;;
  hosts-add*|hosts-remove*)
    echo "$*" >> "$TEST_DIR/calls"; hold save save
    exec "$REAL_SCRIPT" "$@" ;;
  *) exec sleep "35.$RUN_MARK" ;;
esac
STUB
  chmod +x "$dir/bin/herdr-sessions"
done
# The watcher switched off: only the read the view asks for can show a change.
replace "$tmp/nowatch/HerdrStore.qml" '^    onFileChanged: root\.hostsReload\(\)$' ''
mkdir -p "$tmp/bin"
cat > "$tmp/bin/hc" <<'FAKE'
#!/usr/bin/env bash
echo '{"seq":1,"terminals":[]}'
exec sleep "35.$RUN_MARK"
FAKE
printf '#!/bin/sh\nexit 1\n' > "$tmp/bin/ssh"
cp "$tmp/bin/ssh" "$tmp/bin/hyprctl"
chmod +x "$tmp/bin/"*

run() { # <case> <theme: dark|light> <text size> [shell copy]
  local dir="$tmp/run-$1-$2-$3" log
  log="$dir/qs.log"
  mkdir -p "$dir/home/.config/omarchy" "$dir/home/.cache/omarchy-herdr" "$dir/home/.local/state/omarchy/current/theme" "$dir/run"
  chmod 700 "$dir/run"
  # The two themes tests/ui-contrast.cjs measures.
  if [[ $2 == light ]]; then
    printf 'foreground = "#263D40"\nbackground = "#EEE8DA"\naccent = "#795334"\nurgent = "#A3362B"\n'
  else
    printf 'foreground = "#e8dfc4"\nbackground = "#14282d"\naccent = "#d3ae78"\nurgent = "#e8806a"\n'
  fi > "$dir/home/.local/state/omarchy/current/theme/colors.toml"
  printf '%s\n' "$3" > "$dir/home/.cache/omarchy-herdr/text-scale"
  local hosts='"alpha","beta"'
  if [[ $1 == long || $1 == busy ]]; then hosts=$(printf '"host-%s",' {1..30}); hosts=${hosts%,}; fi
  if [[ $1 == look ]]; then hosts='"workstation","laptop","build-box","old-server","nas"'; fi
  printf '{"other":{"keep":true},"hosts":[%s]}\n' "$hosts" > "$dir/home/.config/omarchy/herdr.json"
  echo '{"ok":true,"hosts":[{"name":"gamma","from":["ssh config","Tailscale"],"offline":false},{"name":"media-player","from":["Tailscale"],"offline":true}]}' > "$dir/suggest"
  if [[ $1 == look ]]; then
    echo '{"ok":true,"version":"0.9.5","config":"issues","note":"unknown key \"theme.colour\" in line 12 of the file, did you mean theme.color?"}' > "$dir/health-laptop"
    echo '{"ok":false,"error":"build-box: ssh login refused"}' > "$dir/health-build-box"
    echo '{"ok":true,"version":"0.8.2","config":"unknown","note":""}' > "$dir/health-old-server"
    echo '{"ok":false,"error":"nas timed out"}' > "$dir/health-nas"
  fi
  touch "$dir/calls" "$dir/ended"
  env -u HYPRLAND_INSTANCE_SIGNATURE -u WAYLAND_DISPLAY RUN_MARK=$$ CASE=$1 SHOT="${shots:+$shots/hosts-$1-$2-$3}" TEST_DIR=$dir \
    HOME=$dir/home REAL_SCRIPT=$here/bin/herdr-sessions \
    XDG_STATE_HOME=$dir/home/.local/state XDG_CONFIG_HOME=$dir/home/.config XDG_CACHE_HOME=$dir/home/.cache XDG_RUNTIME_DIR=$dir/run \
    QT_QPA_PLATFORM=offscreen PATH="$tmp/bin:$PATH" \
    timeout 40 qs -p "$tmp/${4:-shell}/host-view.qml" > "$log" 2>&1 || { cat "$log"; echo "FAIL: case $1 $2 $3"; return 1; }
  grep -ao 'PASS: .*' "$log" || true
  if grep -aE 'RangeError|TypeError|ReferenceError|Binding loop' "$log"; then echo "FAIL: case $1 logged an error"; return 1; fi
}

shots=${1-}
[[ -z $shots ]] || { mkdir -p "$shots"; shots=$(cd "$shots" && pwd); }
pids=()
for c in keys remove config busy save unload; do run "$c" dark 1.0 & pids+=($!); done
run reading dark 1.0 & pids+=($!)
run nowatch dark 1.0 nowatch & pids+=($!)
run orphan dark 1.0 nowatch & pids+=($!)
run early dark 1.0 & pids+=($!)
run long dark 0.8 & pids+=($!)
run long dark 1.6 & pids+=($!)
for theme in dark light; do
  for size in 0.8 1.6; do run look "$theme" "$size" & pids+=($!); done
done
failed=0
for p in "${pids[@]}"; do wait "$p" || failed=1; done
exit "$failed"
