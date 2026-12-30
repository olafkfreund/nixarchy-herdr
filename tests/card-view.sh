#!/usr/bin/env bash
# Runs tests/card-view.qml headless: the real Card.qml in the installed Omarchy
# shell's own modules, one case per qs run. Needs qs and an installed
# omarchy-shell, so it runs locally, not in CI. HOME, herdr-sessions and hc are
# fakes: it never reads the real host file or starts the real hc.
# Usage: tests/card-view.sh [screenshot directory]
set -euo pipefail
here=$(cd "$(dirname "$0")/.." && pwd)
shell=$(dirname "$(readlink -f "$(command -v omarchy-shell)")")/../shell
[[ -f $shell/shell.qml ]] || { echo "SKIP: no omarchy shell found"; exit 0; }
tmp=$(mktemp -d)
# The fakes' sleep carries this run's pid, so cleanup touches nothing else.
trap 'pkill -f "[s]leep 34\.$$" 2>/dev/null || true; rm -rf "$tmp"' EXIT
mkdir -p "$tmp/shell/bin" "$tmp/bin"
for d in "$shell"/*/; do ln -s "$d" "$tmp/shell/$(basename "$d")"; done
cp "$here"/{HerdrActions,HerdrModel,HerdrStore,ConfirmOverlay,Card}.qml "$here/qmldir" "$here/tests/card-view.qml" "$tmp/shell/"
# A qmldir hides unlisted types from a root file in its directory.
printf '%s\n' "HerdrModel 1.0 HerdrModel.qml" "Card 1.0 Card.qml" "ConfirmOverlay 1.0 ConfirmOverlay.qml" >> "$tmp/shell/qmldir"

# Lists never answer: the test hands the store its data. An action is logged.
cat > "$tmp/shell/bin/herdr-sessions" <<'STUB'
#!/usr/bin/env bash
case "$*" in
  list|app-list*|*" list") exec sleep "34.$RUN_MARK" ;;
  peek*)
    echo "$*" >> "$TEST_DIR/calls"
    printf '{"ok":true,"output":"line 1'
    for ((i = 2; i <= 40; i++)); do printf '\\nline %s' "$i"; done
    printf '"}\n' ;;
  *) echo "$*" >> "$TEST_DIR/calls"; printf '{"ok":true,"error":""}\n' ;;
esac
STUB
cat > "$tmp/bin/hc" <<'FAKE'
#!/usr/bin/env bash
echo '{"seq":1,"terminals":[]}'
exec sleep "34.$RUN_MARK"
FAKE
chmod +x "$tmp/shell/bin/herdr-sessions" "$tmp/bin/hc"

run() { # <case> <theme: dark|light> <text size>
  local dir="$tmp/$1-$2-$3" log
  log="$dir/qs.log"
  mkdir -p "$dir/home/.config/omarchy" "$dir/home/.local/state/omarchy/current/theme" "$dir/run"
  chmod 700 "$dir/run"
  # The two themes tests/ui-contrast.cjs measures.
  if [[ $2 == light ]]; then
    printf 'foreground = "#263D40"\nbackground = "#EEE8DA"\naccent = "#795334"\nurgent = "#A3362B"\n'
  else
    printf 'foreground = "#e8dfc4"\nbackground = "#14282d"\naccent = "#d3ae78"\nurgent = "#e8806a"\n'
  fi > "$dir/home/.local/state/omarchy/current/theme/colors.toml"
  RUN_MARK=$$ CASE=$1 TEXT_SCALE=$3 SHOT="${shots:+$shots/$1-$2-$3.png}" TEST_DIR=$dir HOME=$dir/home \
    XDG_STATE_HOME=$dir/home/.local/state XDG_CONFIG_HOME=$dir/home/.config XDG_CACHE_HOME=$dir/home/.cache XDG_RUNTIME_DIR=$dir/run \
    QT_QPA_PLATFORM=offscreen PATH="$tmp/bin:$PATH" \
    timeout 30 qs -p "$tmp/shell/card-view.qml" > "$log" 2>&1 || { cat "$log"; echo "FAIL: case $1 $2 $3"; return 1; }
  grep -ao 'PASS: .*' "$log" || true
  # A type error the engine swallows still fails the case.
  if grep -aE 'RangeError|TypeError|ReferenceError|Binding loop' "$log"; then echo "FAIL: case $1 logged an error"; return 1; fi
}

shots=${1-}
[[ -z $shots ]] || { mkdir -p "$shots"; shots=$(cd "$shots" && pwd); }
pids=()
for c in list follow dialog names filter pointer small peek peeksmall; do run "$c" dark 1.0 & pids+=($!); done
for theme in dark light; do
  for size in 0.8 1.6; do run look "$theme" "$size" & pids+=($!); done
done
# The filter line's colours, for the screenshots.
run filter light 1.0 & pids+=($!)
run peek light 1.0 & pids+=($!)
failed=0
for p in "${pids[@]}"; do wait "$p" || failed=1; done
exit "$failed"
