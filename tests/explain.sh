#!/usr/bin/env bash
# Runs tests/explain.qml headless: two real HerdrModels and a stub script whose
# explain answers late for one pane. Never starts the real hc, herdr or ssh.
set -euo pipefail
here=$(cd "$(dirname "$0")/.." && pwd)
tmp=$(mktemp -d)
# The fake's sleep carries this run's pid, so cleanup touches nothing else.
trap 'pkill -f "[s]leep 32\.$$" 2>/dev/null || true; rm -rf "$tmp"' EXIT
mkdir -p "$tmp/shell/bin" "$tmp/bin" "$tmp/home/.config/omarchy"
cp "$here/qmldir" "$here/HerdrActions.qml" "$here/HerdrModel.qml" "$here/HerdrStore.qml" "$here/tests/explain.qml" "$tmp/shell/"
printf '%s\n' "HerdrModel 1.0 HerdrModel.qml" >> "$tmp/shell/qmldir"
cp -r "$here/tests/app-subscription-stubs/Commons" "$tmp/shell/Commons"
printf '{"hosts":[]}\n' > "$tmp/home/.config/omarchy/herdr.json"

# Every call is logged. w1:p1's explain answers after 1.5 s, w1:p2's at once.
cat > "$tmp/shell/bin/herdr-sessions" <<'STUB'
#!/usr/bin/env bash
echo "$*" >> "$TEST_DIR/calls"
case "$*" in
  list) printf '{"ok":true,"error":"","sessions":[{"name":"s1","host":"","running":true,"readable":true,"agents":2,"blocked":2,"agentList":[{"pane":"w1:p1","status":"blocked","title":"one"},{"pane":"w1:p2","status":"blocked","title":"two"}]}]}\n' ;;
  app-list*) printf '{"ok":true,"error":"","sessions":[],"machines":[],"appErrors":[],"appErrorCount":0}\n' ;;
  "explain s1 w1:p1") sleep 1.5; printf '{"ok":true,"agent":"claude","state":"blocked","rule":"r","evidence":"from p1","note":""}\n' ;;
  "explain s1 w1:p2") printf '{"ok":true,"agent":"claude","state":"blocked","rule":"r","evidence":"from p2","note":""}\n' ;;
  "peek s1 w1:p1") sleep 1.5; printf '{"ok":true,"output":"screen of p1"}\n' ;;
  "peek s1 w1:p2") printf '{"ok":true,"output":"screen of p2"}\n' ;;
  *) printf '{"ok":false,"error":"unexpected"}\n'; exit 1 ;;
esac
STUB

cat > "$tmp/bin/hc" <<'FAKE'
#!/usr/bin/env bash
echo '{"seq":1,"terminals":[]}'
trap 'kill "$!"' TERM
sleep "32.$RUN_MARK" &
wait
FAKE
chmod +x "$tmp/shell/bin/herdr-sessions" "$tmp/bin/hc"

RUN_MARK=$$ TEST_DIR=$tmp HOME=$tmp/home QT_QPA_PLATFORM=offscreen PATH="$tmp/bin:$PATH" \
  timeout 30 qs -p "$tmp/shell/explain.qml"
