#!/usr/bin/env bash
# Runs tests/shared-store.qml headless: two real HerdrModels on one HerdrStore,
# with a fake hc and a stub script. Never starts the real hc or ssh.
set -euo pipefail
here=$(cd "$(dirname "$0")/.." && pwd)
tmp=$(mktemp -d)
# The fake's sleep carries this run's pid, so cleanup touches nothing else.
trap 'pkill -f "[s]leep 32\.$$" 2>/dev/null || true; rm -rf "$tmp"' EXIT
mkdir -p "$tmp/shell/bin" "$tmp/bin" "$tmp/home/.config/omarchy"
cp "$here/qmldir" "$here/HerdrActions.qml" "$here/HerdrModel.qml" "$here/HerdrStore.qml" "$here/tests/shared-store.qml" "$here/tests/late-hosts.qml" "$tmp/shell/"
# A qmldir hides unlisted types from a root file in its directory; the plugin never loads HerdrModel that way.
printf '%s\n' "HerdrModel 1.0 HerdrModel.qml" >> "$tmp/shell/qmldir"
cp -r "$here/tests/app-subscription-stubs/Commons" "$tmp/shell/Commons"
printf '{"hosts":["razer"]}\n' > "$tmp/home/.config/omarchy/herdr.json"

# Every call is logged. razer answers with one running server it cannot read.
cat > "$tmp/shell/bin/herdr-sessions" <<'STUB'
#!/usr/bin/env bash
echo "$*" >> "$TEST_DIR/calls"
case "$*" in
  list) printf '{"ok":true,"error":"","sessions":[{"name":"loc","host":"","running":true,"readable":true,"agents":0,"agentList":[]}]}\n' ;;
  "--host razer list") printf '{"ok":true,"error":"","sessions":[{"name":"rem","host":"razer","running":true,"readable":false,"agents":0,"agentList":[]}]}\n' ;;
  app-list*)
    [[ -e $TEST_DIR/slow ]] && sleep 1.5
    printf '{"ok":true,"error":"","sessions":[{"kind":"app","name":"space s","host":"","spaceId":"s","running":true,"readable":true,"agents":0,"agentList":[]}],"machines":[],"appErrors":["layout.toml: bad"],"appErrorCount":1}\n' ;;
  *) printf '{"ok":false,"error":"unexpected"}\n'; exit 1 ;;
esac
STUB

cat > "$tmp/bin/hc" <<'FAKE'
#!/usr/bin/env bash
echo start >> "$TEST_DIR/hc-starts"
echo '{"seq":1,"terminals":[]}'
trap 'kill "$!"' TERM
sleep "32.$RUN_MARK" &
wait
FAKE
chmod +x "$tmp/shell/bin/herdr-sessions" "$tmp/bin/hc"

RUN_MARK=$$ TEST_DIR=$tmp HOME=$tmp/home QT_QPA_PLATFORM=offscreen PATH="$tmp/bin:$PATH" \
  timeout 30 qs -p "$tmp/shell/shared-store.qml"

# Again with no hosts file at the start: the run creates it (#42).
rm -f -- "$tmp/home/.config/omarchy/herdr.json" "$tmp/calls" "$tmp/slow"
RUN_MARK=$$ TEST_DIR=$tmp HOME=$tmp/home QT_QPA_PLATFORM=offscreen PATH="$tmp/bin:$PATH" \
  timeout 40 qs -p "$tmp/shell/late-hosts.qml"
