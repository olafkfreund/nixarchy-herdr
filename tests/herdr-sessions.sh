#!/bin/bash
# Cases for bin/herdr-sessions, run against fakes: nothing here reaches a real
# herdr server, ssh or Hyprland. Each case runs the script in a temp HOME with
# fake herdr, ssh and hyprctl first on PATH, and the fake herdr is steered by
# FAKE_* variables. Prints `ok <case>` or `FAIL <case>`, exits 0 only if every
# case passed.
#
#   bash tests/herdr-sessions.sh

set -u

here=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
script="$here/../bin/herdr-sessions"

tmp=$(mktemp -d) || exit 1
# Background processes the cases start, so none outlives the run.
bg=()
stop_bg() {
  local p
  # The child first: killing its bash alone would leave the sleep behind.
  for p in "${bg[@]}"; do pkill -P "$p"; kill "$p"; wait "$p"; done 2>/dev/null
  bg=()
  if [[ -f ${FAKE_APP_PID_FILE-} ]]; then
    kill "$(cat "$FAKE_APP_PID_FILE")" 2>/dev/null || true
  fi
}
trap 'stop_bg; rm -rf -- "$tmp"' EXIT
mkdir -p "$tmp/bin" "$tmp/home" "$tmp/run"
chmod 700 "$tmp/run"

export HOME="$tmp/home" XDG_RUNTIME_DIR="$tmp/run" XDG_CACHE_HOME="$tmp/home/.cache"
export PATH="$tmp/bin:$PATH"
export FAKE_LOG="$tmp/log" FAKE_CLIENTS="$tmp/clients"
export FAKE_PROC_DIR="$tmp/proc" FAKE_KILL_LOG="$tmp/kill-log"
export FAKE_HC_ARGS="$tmp/hc-args" FAKE_APP_ARGS="$tmp/app-args"
export FAKE_APP_PID_FILE="$tmp/app-pid" FAKE_APP_OPEN="$tmp/app-open"
export FAKE_APP_ERROR_ONCE_FILE="$tmp/app-error-once"
export FAKE_REAL_PGREP
FAKE_REAL_PGREP=$(command -v pgrep)
# Anything herdr set in the calling shell is not the fake's business.
for var in ${!HERDR_@}; do unset "$var"; done
# And no config of the user's may be found: HOME decides.
unset XDG_CONFIG_HOME

# The fake herdr. `session list` names one running session, s1; its snapshot
# has one agent, or FAKE_AGENTS and FAKE_TABS in its place, and is padded out
# to FAKE_SNAPSHOT_BYTES. Every call logs its
# argv to FAKE_LOG, one argument per line.
cat > "$tmp/bin/herdr" <<'FAKE'
#!/bin/bash
printf '%s\n' "$@" >> "$FAKE_LOG"
name=s1
if [[ ${1-} == --session ]]; then name=$2; shift 2; fi
case "$1 ${2-}" in
  "session list")
    sleep "${FAKE_LIST_SLEEP:-0}" >/dev/null 2>&1
    if [[ -n ${FAKE_LIST_RAW+x} ]]; then printf '%s' "$FAKE_LIST_RAW"
    else printf '{"sessions":%s}\n' "$FAKE_SESSIONS"; fi
    [[ -z ${FAKE_LIST_NL-} ]] || head -c "$FAKE_LIST_NL" /dev/zero | tr '\0' '\n'
    exit "${FAKE_LIST_RC:-0}" ;;
  "api snapshot")
    sleep_var="FAKE_SNAPSHOT_SLEEP_$name"
    body_var="FAKE_SNAPSHOT_BODY_$name"
    printf 'snapshot-pid %s %s\n' "$name" "$$" >> "$FAKE_LOG"
    # stdout off the sleep, or a killed fake would leave it holding the pipe.
    sleep "${!sleep_var:-${FAKE_SNAPSHOT_SLEEP:-0}}" >/dev/null 2>&1
    if [[ -n ${!body_var-} ]]; then printf '%s\n' "${!body_var}"; exit; fi
    pad=$(head -c "${FAKE_SNAPSHOT_BYTES:-0}" /dev/zero | tr '\0' x)
    agents=${FAKE_AGENTS:-'[{"agent_status":"idle","pane_id":"w1:p1","workspace_id":"ws1","terminal_title":"fake agent"}]'}
    printf '{"result":{"snapshot":{"version":"fake","pad":"%s","workspaces":[{"workspace_id":"ws1","label":"proj"}],"tabs":%s,"agents":%s}}}\n' \
      "$pad" "${FAKE_TABS:-[]}" "$agents" ;;
  "agent prompt")
    printf 'prompt-pid %s\n' "$$" >> "$FAKE_LOG"
    if [[ ${FAKE_IGNORE_TERM-} == 1 ]]; then trap '' TERM; fi
    # exec, so the pid logged is the one waiting and a TERM to it ends the wait.
    [[ -z ${FAKE_PROMPT_SLEEP-} ]] || exec sleep "$FAKE_PROMPT_SLEEP" >/dev/null 2>&1
    exit "${FAKE_PROMPT_RC:-0}" ;;
  "agent get")
    sleep "${FAKE_GET_SLEEP:-0}" >/dev/null 2>&1
    # The pad goes first, so an answer cut short at a cap has no status left.
    pad=$(head -c "${FAKE_AGENT_GET_BYTES:-0}" /dev/zero | tr '\0' x)
    printf '{"result":{"agent":{"pad":"%s","agent_status":"%s"}}}\n' "$pad" "${FAKE_AGENT_STATUS:-idle}" ;;
  "agent read")
    sleep "${FAKE_READ_SLEEP:-0}" >/dev/null 2>&1
    if [[ -n ${FAKE_READ_RC-} ]]; then printf '%s' "${FAKE_READ_ERR-}" >&2; exit "$FAKE_READ_RC"; fi
    if [[ -n ${FAKE_SCREEN_FILE-} ]]; then cat "$FAKE_SCREEN_FILE"
    elif [[ -n ${FAKE_SCREEN_BYTES-} ]]; then
      head -c "$FAKE_SCREEN_BYTES" /dev/zero | tr '\0' x
      printf '%s' "${FAKE_SCREEN_SUFFIX-}"
    else
      printf '%s' "${FAKE_SCREEN-screen}"
    fi ;;
  "agent explain")
    [[ -z ${FAKE_LOG_STDIN-} ]] || printf 'explain-stdin %s\n' "$(readlink /proc/$$/fd/0)" >> "$FAKE_LOG"
    sleep "${FAKE_EXPLAIN_SLEEP:-0}" >/dev/null 2>&1
    [[ -z ${FAKE_EXPLAIN_BYTES-} ]] || head -c "$FAKE_EXPLAIN_BYTES" /dev/zero | tr '\0' ' '
    printf '%s' "${FAKE_EXPLAIN-}"
    [[ -z ${FAKE_EXPLAIN_NL-} ]] || head -c "$FAKE_EXPLAIN_NL" /dev/zero | tr '\0' '\n'
    printf '%s' "${FAKE_EXPLAIN_ERR-}" >&2
    [[ -z ${FAKE_EXPLAIN_ERR_BYTES-} ]] || head -c "$FAKE_EXPLAIN_ERR_BYTES" /dev/zero | tr '\0' e >&2
    exit "${FAKE_EXPLAIN_RC:-0}" ;;
  "agent focus")
    if [[ ${FAKE_IGNORE_TERM-} == 1 ]]; then trap '' TERM; fi
    exec sleep "${FAKE_FOCUS_SLEEP:-0}" ;;
  "session delete") exit 0 ;;
  "machine list")
    sleep "${FAKE_MACHINE_SLEEP:-0}" >/dev/null 2>&1
    printf '%s\n' "${FAKE_MACHINES-[]}" ;;
  "config check")
    if [[ -n ${HERDR_CONFIG_PATH-} ]]; then
      printf '%s' "$HERDR_CONFIG_PATH" > "$FAKE_LOG.checked"; cat "$HERDR_CONFIG_PATH" > "$FAKE_LOG.bytes"
      stat -c %a "$HERDR_CONFIG_PATH" > "$FAKE_LOG.mode"
    fi
    eval "${FAKE_CHECK_HOOK-}"
    sleep "${FAKE_CHECK_SLEEP:-0}" >/dev/null 2>&1
    printf '%b' "${FAKE_CHECK-config: ok\n}"; exit "${FAKE_CHECK_RC:-0}" ;;
  "--version "*) printf '%s\n' "${FAKE_VERSION-herdr 0.9.5}" ;;
  *) exit 1 ;;
esac
FAKE

# The fake ssh records what it was asked and answers nothing, which is an
# unreachable host as far as the script can tell. With FAKE_SSH_RUN set it runs
# the remote command here instead, against the fake herdr. FAKE_SSH_PIPE as
# well hands its output to a reader that takes one byte and leaves, which is
# what sshd closing the command's stdout looks like from the other end.
cat > "$tmp/bin/ssh" <<'FAKE'
#!/bin/bash
printf '%s\n' "$@" >> "$FAKE_LOG"
printf 'ssh-pid %s\n' "$$" >> "$FAKE_LOG"
printf '%s' "${FAKE_SSH_ERR-}" >&2
[[ -z ${FAKE_SSH_ERR_BYTES-} ]] || head -c "$FAKE_SSH_ERR_BYTES" /dev/zero | tr '\0' e >&2
# A master that stays behind holds the stderr it was started with.
[[ -z ${FAKE_SSH_HOLD-} ]] || { sleep "$FAKE_SSH_HOLD" >/dev/null & }
printf '%s' "${FAKE_SSH_OUT-}"
[[ -z ${FAKE_SSH_NL-} ]] || head -c "$FAKE_SSH_NL" /dev/zero | tr '\0' '\n'
[[ -n ${FAKE_SSH_RUN-} ]] || exit "${FAKE_SSH_RC:-0}"
sleep "${FAKE_SSH_SLEEP:-0}" >/dev/null 2>&1
while [[ $# -gt 0 && $1 != -- ]]; do shift; done
shift 2
if [[ -n ${FAKE_SSH_HOME-} ]]; then export HOME=$FAKE_SSH_HOME; unset XDG_CACHE_HOME; fi
# Only the first bytes of what was sent arrive.
[[ -z ${FAKE_SSH_CUT-} ]] || { head -c "$FAKE_SSH_CUT" | bash -c "$*"; exit; }
# config-receive's answer is lost: 1 after it ran, 2 while it still runs.
case ${FAKE_SSH_LOSE-}$* in
  1*config-receive*) bash -c "$*" > "$FAKE_LOG.lost"; exit 255 ;;
  3*config-receive*) exit 255 ;; # never ran
  5*config-receive*) bash -c "$*" | true; exit 255 ;; # nobody reads the answer
  4*config-receive*) bash -c "$*" > "$FAKE_LOG.lost"; head -c 9000000 /dev/zero | tr '\0' ' '; exit 0 ;;
  2*config-receive*) cat > "$FAKE_LOG.sent"
    (sleep 1; exec bash -c "$*" < "$FAKE_LOG.sent") > "$FAKE_LOG.lost" 2>&1 & exit 255 ;;
esac
[[ -z ${FAKE_SSH_PIPE-} ]] || { bash -c "$*" | head -c 1 >/dev/null; exit; }
exec bash -c "$*"
FAKE

# The fake hyprctl's windows are whatever FAKE_CLIENTS holds; every other
# call, dispatch included, does nothing.
cat > "$tmp/bin/hyprctl" <<'FAKE'
#!/bin/sh
if [ "$1" = clients ]; then
  [ -z "${FAKE_CLIENTS_FAIL-}" ] || exit 1
  sleep "${FAKE_CLIENTS_SLEEP:-0}"
  cat "$FAKE_CLIENTS"
elif [ "$1" = dispatch ]; then
  printf 'dispatch %s\n' "$2" >> "$FAKE_LOG"
  exit "${FAKE_DISPATCH_RC:-0}"
else echo "[]"; fi
FAKE
cat > "$tmp/bin/ss" <<'FAKE'
#!/bin/bash
printf '%s\n' "${FAKE_SS_LINES-}"
FAKE
cat > "$tmp/bin/tailscale" <<'FAKE'
#!/bin/bash
sleep "${FAKE_TAILSCALE_SLEEP:-0}" >/dev/null 2>&1
[[ -z ${FAKE_TAILSCALE_HOLD-} ]] || { sleep "$FAKE_TAILSCALE_HOLD" & printf 'left-behind %s\n' "$!" >> "$FAKE_LOG"; }
printf '%s' "${FAKE_TAILSCALE-}"
[[ -z ${FAKE_TAILSCALE_BYTES-} ]] || head -c "$FAKE_TAILSCALE_BYTES" /dev/zero | tr '\0' ' '
exit "${FAKE_TAILSCALE_RC:-0}"
FAKE
cat > "$tmp/bin/hc" <<'FAKE'
#!/bin/bash
printf 'hc-pid %s %s\n' "$$" "$*" >> "$FAKE_LOG"
if [[ $1 != events && $1 != machine ]]; then
  printf 'hc-call %s\n' "$1" >> "$FAKE_LOG"
  printf '%s\0' "$@" > "$FAKE_HC_ARGS.$1"
  if [[ $1 == send && -n ${FAKE_HC_SEND_SLEEP-} ]]; then exec sleep "$FAKE_HC_SEND_SLEEP"; fi
  if [[ $1 == read && -n ${FAKE_HC_READ_SLEEP-} ]]; then exec sleep "$FAKE_HC_READ_SLEEP"; fi
  cmd=${1^^}
  rc_var="FAKE_HC_${cmd}_RC"
  out_var="FAKE_HC_${cmd}_OUT"
  if [[ ${!rc_var:-0} != 0 ]]; then
    printf '{"error":{"kind":"blocked","message":"%s","hint":"retry"}}\n' "${FAKE_HC_MESSAGE:-hc $1 refused}" >&2
    exit "${!rc_var}"
  fi
  [[ -z ${FAKE_HC_OUT_BYTES-} ]] || head -c "$FAKE_HC_OUT_BYTES" /dev/zero | tr '\0' x
  printf '%s\n' "${!out_var-}"
  exit
fi
case "$1 $2" in
  'events --json')
    if [[ -n ${FAKE_HC_SNAPSHOT_BYTES-} ]]; then
      head -c "$FAKE_HC_SNAPSHOT_BYTES" /dev/zero | tr '\0' x
      printf '\n'
    # A file, for one too large for the environment.
    elif [[ -n ${FAKE_HC_SNAPSHOT_FILE-} ]]; then cat "$FAKE_HC_SNAPSHOT_FILE"
    else printf '%s\n' "$FAKE_HC_SNAPSHOT"; fi
    if [[ -n ${FAKE_HC_SLEEP_AFTER_SNAPSHOT-} ]]; then
      exec -a "$FAKE_HC_SLEEP_MARKER" sleep "$FAKE_HC_SLEEP_AFTER_SNAPSHOT"
    fi
    # An idle core sends nothing after the snapshot (a heartbeat is 15 s apart).
    [[ -z ${FAKE_HC_IDLE-} ]] || exec sleep 30
    while :; do printf '{"heartbeat":true}\n'; sleep 0.2; done ;;
  'machine ls') printf '%s\n' "$FAKE_HC_MACHINES" ;;
  *) exit 1 ;;
esac
FAKE
cat > "$tmp/bin/herdr-app" <<'FAKE'
#!/bin/bash
if [[ $# == 0 ]]; then
  printf '%s\n' "$$" > "$FAKE_APP_PID_FILE"
  jq -n --argjson pid "$$" '[{pid:$pid,address:"0x99",workspace:{name:"1"}}]' > "$FAKE_CLIENTS"
  : > "$FAKE_APP_OPEN"
  exec sleep 30
fi
if [[ $1 == do ]]; then
  printf 'app-call %s\n' "$2" >> "$FAKE_LOG"
  printf '%s\0' "$@" > "$FAKE_APP_ARGS.$2"
  if [[ -n ${FAKE_APP_DO_ERROR_ONCE-} && ! -e $FAKE_APP_ERROR_ONCE_FILE ]]; then
    : > "$FAKE_APP_ERROR_ONCE_FILE"
    printf '{"error":"%s"}\n' "$FAKE_APP_DO_ERROR_ONCE"
    exit 1
  fi
  if [[ -n ${FAKE_APP_DO_ERROR-} ]]; then
    printf '{"error":"%s"}\n' "$FAKE_APP_DO_ERROR"
    exit 1
  fi
  printf '{"id":"sp1"}\n'
  exit
fi
if [[ $1 == status ]]; then
  printf 'app-call-status\n' >> "$FAKE_LOG"
  case ${FAKE_APP_STATUS_FAIL-} in
    fail) echo 'status failed' >&2; exit 1 ;;
    hang) exec sleep 5 ;;
    garbage) printf 'not json{\n'; exit ;;
    huge) printf '{"errors":["x"]'; head -c 1048570 /dev/zero | tr '\0' ' '; printf '}\n'; exit ;;
  esac
  printf '%s\n' "$FAKE_APP_STATUS"
  exit
fi
if [[ -e $FAKE_APP_OPEN ]]; then printf '%s\n' "$FAKE_APP_LS"; exit; fi
case ${FAKE_APP_LS_FAIL-} in
  refused) echo 'Connection refused' >&2; exit 1 ;;
  other) echo 'unexpected failure' >&2; exit 1 ;;
esac
printf '%s\n' "$FAKE_APP_LS"
FAKE
cat > "$tmp/bin/pgrep" <<'FAKE'
#!/bin/bash
if [[ $1 == -x && ${2-} == *herdr-app* ]]; then
  # The process name the app runs under: plain, or a Nix wrapper's.
  grep -Exq -- "$2" <<< "${FAKE_APP_COMM:-herdr-app}" || exit 1
  [[ -z ${FAKE_APP_PIDS-} ]] || printf '%s\n' "$FAKE_APP_PIDS"
  [[ ! -f $FAKE_APP_PID_FILE ]] || cat "$FAKE_APP_PID_FILE"
else exec "$FAKE_REAL_PGREP" "$@"; fi
FAKE
cat > "$tmp/bin/kill" <<'FAKE'
#!/bin/bash
signal=$1 pid=$2
if [[ $signal == -0 ]]; then
  [[ ! -f $FAKE_PROC_DIR/$pid/dead ]]
  exit
fi
printf '%s %s\n' "$signal" "$pid" >> "$FAKE_KILL_LOG"
if [[ $signal == -KILL || ${FAKE_TERM_STICKS-} != 1 ]]; then
  : > "$FAKE_PROC_DIR/$pid/dead"
elif [[ -n ${FAKE_CHANGE_START_ON_TERM-} ]]; then
  printf '%s\n' "$FAKE_CHANGE_START_ON_TERM" > "$FAKE_PROC_DIR/$pid/stat"
fi
FAKE
cat > "$tmp/disable-kill" <<'FAKE'
enable -n kill
FAKE
cat > "$tmp/bin/setsid" <<'FAKE'
#!/bin/bash
exec "$@"
FAKE
cat > "$tmp/bin/uwsm-app" <<'FAKE'
#!/bin/bash
printf 'uwsm-launched\n' >> "$FAKE_LOG"
[[ ${1-} == -- ]] && shift
exec "$@"
FAKE
cat > "$tmp/bin/foot" <<'FAKE'
#!/bin/bash
printf 'umask-seen %s\n' "$(umask)" >> "$FAKE_LOG"
printf 'term-pid %s\n' "$$" >> "$FAKE_LOG"
printf 'foot-launched\n' >> "$FAKE_LOG"
[[ -z ${FAKE_TERM_SLEEP+x} ]] || exec sleep "$FAKE_TERM_SLEEP"
exit "${FAKE_FOOT_RC:-0}"
FAKE
# The launcher tries the desktop's terminal first (#18), so it is faked as
# well: a test must never open a real window. Same knob as foot.
cp "$tmp/bin/foot" "$tmp/bin/xdg-terminal-exec"
chmod +x "$tmp/bin/herdr" "$tmp/bin/ssh" "$tmp/bin/hyprctl" "$tmp/bin/ss" "$tmp/bin/hc" "$tmp/bin/tailscale" "$tmp/bin/herdr-app" "$tmp/bin/pgrep" "$tmp/bin/kill" \
  "$tmp/bin/setsid" "$tmp/bin/uwsm-app" "$tmp/bin/foot" "$tmp/bin/xdg-terminal-exec"

failed=0
# check <case> <command...>: the command's status is the verdict, its output
# is dropped.
check() {
  local name="$1"; shift
  if "$@" >/dev/null 2>&1; then echo "ok $name"; else echo "FAIL $name"; failed=1; return 1; fi
}

# Each case starts with a clean log and the fake's defaults.
reset() {
  if [[ -f $FAKE_APP_PID_FILE ]]; then
    kill "$(cat "$FAKE_APP_PID_FILE")" 2>/dev/null || true
  fi
  rm -f -- "$FAKE_APP_PID_FILE" "$FAKE_APP_OPEN" "$FAKE_APP_ERROR_ONCE_FILE" \
    "$FAKE_HC_ARGS".* "$FAKE_APP_ARGS".*
  : > "$FAKE_LOG"
  : > "$FAKE_KILL_LOG"
  echo "[]" > "$FAKE_CLIENTS"
  export FAKE_SESSIONS='[{"name":"s1","default":false,"running":true,"session_dir":"/nonexistent"}]'
  unset FAKE_SNAPSHOT_BYTES FAKE_SNAPSHOT_SLEEP FAKE_PROMPT_RC FAKE_AGENT_STATUS \
    FAKE_AGENT_GET_BYTES FAKE_SCREEN FAKE_SSH_RUN FAKE_SSH_PIPE FAKE_PROMPT_SLEEP \
    FAKE_AGENTS FAKE_TABS FAKE_FOCUS_SLEEP FAKE_GET_SLEEP FAKE_READ_SLEEP \
    FAKE_LIST_SLEEP FAKE_IGNORE_TERM FAKE_SSH_SLEEP FAKE_CLIENTS_SLEEP \
    FAKE_SCREEN_BYTES FAKE_SCREEN_SUFFIX HERDR_TEST_NEW_DEADLINE \
    FAKE_SS_LINES FAKE_TERM_STICKS FAKE_CHANGE_START_ON_TERM FAKE_FOOT_RC FAKE_DISPATCH_RC \
    FAKE_TERM_SLEEP FAKE_HC_SNAPSHOT FAKE_HC_SNAPSHOT_BYTES FAKE_HC_SLEEP_AFTER_SNAPSHOT FAKE_HC_SLEEP_MARKER \
    FAKE_HC_MACHINES FAKE_APP_LS FAKE_APP_LS_FAIL FAKE_VIEW_JSON \
    FAKE_HC_SEND_OUT FAKE_HC_SEND_RC FAKE_HC_SEND_SLEEP FAKE_HC_READ_OUT FAKE_HC_READ_RC \
    FAKE_HC_INTERRUPT_OUT FAKE_HC_INTERRUPT_RC FAKE_HC_KILL_OUT FAKE_HC_KILL_RC \
    FAKE_APP_DO_ERROR FAKE_APP_DO_ERROR_ONCE FAKE_APP_PIDS \
    FAKE_HC_IDLE FAKE_HC_READ_SLEEP FAKE_CLIENTS_FAIL FAKE_APP_STATUS_FAIL FAKE_APP_COMM \
    FAKE_EXPLAIN FAKE_EXPLAIN_ERR FAKE_EXPLAIN_ERR_BYTES FAKE_EXPLAIN_NL FAKE_EXPLAIN_RC FAKE_EXPLAIN_SLEEP FAKE_EXPLAIN_BYTES \
    FAKE_MACHINES FAKE_MACHINE_SLEEP FAKE_CHECK FAKE_CHECK_RC FAKE_CHECK_HOOK FAKE_CHECK_SLEEP FAKE_SSH_HOME FAKE_SSH_CUT FAKE_SSH_LOSE FAKE_VERSION \
    FAKE_TAILSCALE FAKE_TAILSCALE_SLEEP FAKE_TAILSCALE_BYTES FAKE_TAILSCALE_RC FAKE_TAILSCALE_HOLD \
    FAKE_LOG_STDIN FAKE_SSH_RC FAKE_READ_RC FAKE_READ_ERR FAKE_HC_MESSAGE FAKE_HC_OUT_BYTES
  mkdir -p "$HOME/.config/herdr-app"
  rm -f -- "$HOME/.config/herdr-app/view.json"
  export FAKE_HC_SNAPSHOT='{"seq":1,"terminals":[]}'
  export FAKE_HC_MACHINES='{"machines":[]}'
  export FAKE_APP_LS='{"spaces":[]}'
  export FAKE_APP_STATUS='{"errors":[]}'
  export FAKE_HC_SEND_OUT='{"started":true,"status":"working","turn":1,"wait":{"reason":"status","ended":true,"status":"idle","exit_code":0}}'
  export FAKE_HC_READ_OUT='screen'
  export FAKE_HC_INTERRUPT_OUT='{"key":"t1","outcome":"stopped"}'
  export FAKE_HC_KILL_OUT='{}'
  local var
  for var in ${!FAKE_SNAPSHOT_BODY_@} ${!FAKE_SNAPSHOT_SLEEP_@}; do unset "$var"; done
}

# fake_client <args...>: a live process with that command line, for the window
# matching to find; its pid is the last one in bg. The `; :` keeps bash from
# exec-ing sleep in its place, which would lose the args. Waits until the
# command line is readable, or the script could look before it exists.
fake_client() {
  bash -c 'sleep 30; :' "$@" 2>/dev/null &
  bg+=($!)
  local i
  for ((i = 0; i < 100; i++)); do
    grep -qaF 'sleep 30; :' "/proc/$!/cmdline" 2>/dev/null && return 0
    sleep 0.05
  done
}

# fake_windows <pid> <n>: that process owns n windows, 0x10 upwards, and
# nothing else owns any.
fake_windows() {
  jq -n --argjson pid "$1" --argjson n "$2" \
    '[range($n) | {pid: $pid, address: "0x\(. + 10)", workspace: {name: "1"}}]' > "$FAKE_CLIENTS"
}

fake_stat() {
  local pid=$1 start=$2 comm=${3:-herdr} i
  printf '%s (%s) S' "$pid" "$comm"
  for ((i = 0; i < 18; i++)); do printf ' 0'; done
  printf ' %s\n' "$start"
}

fake_server() {
  local pid=$1 start=$2
  mkdir -p "$FAKE_PROC_DIR/$pid"
  rm -f -- "$FAKE_PROC_DIR/$pid/dead"
  printf 'herdr\n' > "$FAKE_PROC_DIR/$pid/comm"
  printf 'herdr\0server\0' > "$FAKE_PROC_DIR/$pid/cmdline"
  fake_stat "$pid" "$start" > "$FAKE_PROC_DIR/$pid/stat"
}

# Case 1: a snapshot bigger than one exec argument may be (128 KB on Linux)
# still lists, with its agents.
reset
out=$(FAKE_SNAPSHOT_BYTES=200000 "$script" list)
check "1 big snapshot" jq -e '.sessions[0].name == "s1"
  and .sessions[0].agentList[0].title == "fake agent"' <<<"$out" ||
  printf '  got: %.200s\n' "$out"

# Case 2: a server that never answers its snapshot does not hold the list up.
# The outer timeout only stops a failing run from hanging the suite.
reset
start=$SECONDS
out=$(FAKE_SNAPSHOT_SLEEP=30 timeout 20 "$script" list)
took=$((SECONDS - start))
# shellcheck disable=SC2016 # $took is a jq variable
check "2 stuck server" jq -e --argjson took "$took" \
  '$took <= 8 and .sessions[0].name == "s1"' <<<"$out" ||
  printf '  took %ss, got: %.200s\n' "$took" "$out"

# Case 3: herdr refusing the prompt is a failure, not a success with whatever
# the screen happens to show.
reset
out=$(printf hi | FAKE_PROMPT_RC=1 FAKE_AGENT_STATUS=blocked "$script" prompt s1 w1:p1)
check "3 prompt refused" jq -e '.ok == false
  and (.error | contains("waiting on a question"))' <<<"$out" ||
  printf '  got: %.200s\n' "$out"

# Case 4: control characters never reach the agent's terminal; the fake logs
# each argument on its own line, so the prompt text is one whole line.
reset
out=$(printf 'a\033[201~b\rc\177d' | "$script" prompt s1 w1:p1)
check "4 control characters" grep -qFx 'a[201~bcd' "$FAKE_LOG" ||
  printf '  logged: %q\n' "$(cat "$FAKE_LOG")"

# Case 5: ssh is told not to forward anything. The fake answers nothing, so
# the list itself fails; only what ssh was handed is checked.
reset
out=$("$script" --host h1 list)
# shellcheck disable=SC2317,SC2329 # called through check; older shellcheck says SC2317
ssh_told_no_forwarding() {
  grep -qFx ForwardAgent=no "$FAKE_LOG" && grep -qFx PermitLocalCommand=no "$FAKE_LOG" &&
    [[ $out == *"unexpected output from h1"* ]]
}
check "5 ssh options" ssh_told_no_forwarding ||
  printf '  got: %.200s\n  logged: %q\n' "$out" "$(cat "$FAKE_LOG")"

# Case 6: a process owning two windows (ghostty, footclient) is matched to
# neither, so open starts a window rather than focusing the wrong one. With
# one window it still matches.
reset
fake_client herdr --session s1
fake_windows "${bg[-1]}" 2
two=$("$script" list)
fake_windows "${bg[-1]}" 1
one=$("$script" list)
stop_bg
# shellcheck disable=SC2016 # $two and $one are jq variables
check "6 one process, two windows" jq -en --argjson two "$two" --argjson one "$one" \
  '$two.sessions[0].windowAddress == "" and $one.sessions[0].windowAddress == "0x10"' ||
  printf '  two: %s, one: %s\n' "$(jq -c '[.sessions[] | .windowAddress]' <<<"$two")" \
    "$(jq -c '[.sessions[] | .windowAddress]' <<<"$one")"

# Case 7: a narrow COLUMNS does not cut the command line short of its
# --session.
reset
fake_client herdr --session s1 "--x$(printf 'x%.0s' {1..200})"
fake_windows "${bg[-1]}" 1
out=$(COLUMNS=40 "$script" list)
stop_bg
check "7 long command line" jq -e '.sessions[0].windowAddress == "0x10"' <<<"$out" ||
  printf '  got: %s\n' "$(jq -c '[.sessions[] | .windowAddress]' <<<"$out")"

# Case 8: a path that merely ends in herdr, like an editor on its source, is
# not herdr.
reset
fake_client vim /tmp/src/herdr --session s1
fake_windows "${bg[-1]}" 1
out=$("$script" list)
stop_bg
check "8 not herdr" jq -e '.sessions[0].windowAddress == ""' <<<"$out" ||
  printf '  got: %s\n' "$(jq -c '[.sessions[] | .windowAddress]' <<<"$out")"

# Case 9: demo mode touches its own file and nothing else in the cache
# directory, however that directory came to hold it.
reset
cache="$XDG_CACHE_HOME/omarchy-herdr"
mkdir -p "$cache/keep"
: > "$cache/keep.txt"
chmod 644 "$cache/keep.txt"
out=$("$script" demo on)
# shellcheck disable=SC2317,SC2329 # called through check; older shellcheck says SC2317
cache_left_alone() {
  [[ -d $cache/keep && $(stat -c %a "$cache/keep.txt") == 644 ]]
}
check "9 demo leaves the cache alone" cache_left_alone ||
  printf '  got: %.200s\n  left: %s\n' "$out" "$(ls -l "$cache")"
"$script" demo off >/dev/null

# Case 10: a remote prompt whose connection is gone stops on the remote host
# too, rather than waiting on the agent there for minutes.
reset
printf hi | FAKE_SSH_RUN=1 FAKE_SSH_PIPE=1 FAKE_PROMPT_SLEEP=60 \
  "$script" --host h1 prompt s1 w1:p1 >/dev/null 2>&1 &
bg+=($!)
pid=""
for ((i = 0; i < 50; i++)); do
  [[ -n $pid ]] || pid=$(awk '$1 == "prompt-pid" { print $2 }' "$FAKE_LOG")
  [[ -n $pid ]] && ! kill -0 "$pid" 2>/dev/null && break
  sleep 0.1
done
# shellcheck disable=SC2317,SC2329 # called through check; older shellcheck says SC2317
prompt_gone() {
  [[ -n $pid ]] && ! kill -0 "$pid" 2>/dev/null
}
check "10 cancelled remote prompt" prompt_gone ||
  printf '  prompt pid %s still running after 5s\n' "${pid:-(never started)}"
# A failing run's prompt is ended here, or it would outlive the suite.
[[ -z $pid ]] || kill "$pid" 2>/dev/null
stop_bg

# Case 11: a remote agent answering with megabytes is read only up to its cap.
# Cut short, the answer has no status, and with nothing on screen either the
# agent is unreachable rather than an answer. The outer timeout only stops a
# failing run from hanging the suite.
reset
start=$SECONDS
out=$(printf hi | FAKE_SSH_RUN=1 FAKE_AGENT_GET_BYTES=3000000 FAKE_SCREEN='' \
  timeout 20 "$script" --host h1 prompt s1 w1:p1)
took=$((SECONDS - start))
# shellcheck disable=SC2016 # $took and $len are jq variables
check "11 big remote agent" jq -e --argjson took "$took" --argjson len "${#out}" \
  '$took <= 10 and $len < 65536 and .ok == false' <<<"$out" ||
  printf '  took %ss, %s bytes, got: %.200s\n' "$took" "${#out}" "$out"

# Case 12: each agent names the tab it sits in. A tab nobody named carries its
# number as its label, and an agent with no tab has none; both come out empty.
reset
out=$(FAKE_TABS='[{"tab_id":"w1:t1","label":"review","number":1},
                   {"tab_id":"w1:t2","label":"2","number":2}]' \
  FAKE_AGENTS='[{"agent_status":"idle","pane_id":"w1:p1","tab_id":"w1:t1","terminal_title":"a1"},
                {"agent_status":"idle","pane_id":"w1:p2","tab_id":"w1:t2","terminal_title":"a2"},
                {"agent_status":"idle","pane_id":"w1:p3","terminal_title":"a3"}]' \
  "$script" list)
check "12 tab names" jq -e '[.sessions[0].agentList[] | .tab] == ["review", "", ""]' <<<"$out" ||
  printf '  got: %s\n' "$(jq -c '[.sessions[0].agentList[]? | .tab]' <<<"$out")"

# Case 13: herdr titles a tab itself as "<number> · <what runs in it>", which
# nobody named either, so it comes out empty too. A real name still shows.
reset
out=$(FAKE_TABS='[{"tab_id":"w1:t1","label":"1 · claude › Code review","number":1},
                   {"tab_id":"w1:t2","label":"12 · x","number":12},
                   {"tab_id":"w1:t3","label":"release","number":3}]' \
  FAKE_AGENTS='[{"agent_status":"idle","pane_id":"w1:p1","tab_id":"w1:t1","terminal_title":"a1"},
                {"agent_status":"idle","pane_id":"w1:p2","tab_id":"w1:t2","terminal_title":"a2"},
                {"agent_status":"idle","pane_id":"w1:p3","tab_id":"w1:t3","terminal_title":"a3"}]' \
  "$script" list)
check "13 auto-titled tabs" jq -e '[.sessions[0].agentList[] | .tab] == ["", "", "release"]' <<<"$out" ||
  printf '  got: %s\n' "$(jq -c '[.sessions[0].agentList[]? | .tab]' <<<"$out")"

# Step 1: each action deadline has its own error, including timeout's 137
# path when a child ignores TERM.
reset
start=$SECONDS
out=$(FAKE_FOCUS_SLEEP=30 "$script" focus s1 w1:p1)
took=$((SECONDS - start))
# shellcheck disable=SC2016 # $took is a jq variable
check "14 focus deadline" jq -e --argjson took "$took" \
  '.error == "timed out: focus" and $took < 6' <<<"$out" ||
  printf '  took %ss, got: %.200s\n' "$took" "$out"

reset
start=$SECONDS
out=$(FAKE_FOCUS_SLEEP=30 FAKE_IGNORE_TERM=1 "$script" focus s1 w1:p1)
took=$((SECONDS - start))
# shellcheck disable=SC2016 # $took is a jq variable
check "15 focus KILL deadline" jq -e --argjson took "$took" \
  '.error == "timed out: focus" and $took < 7' <<<"$out" ||
  printf '  took %ss, got: %.200s\n' "$took" "$out"

reset
out=$(printf hi | FAKE_GET_SLEEP=30 "$script" prompt s1 w1:p1)
check "16 get deadline" jq -e '.error == "timed out: reading the reply"' <<<"$out" ||
  printf '  got: %.200s\n' "$out"

reset
out=$(printf hi | FAKE_READ_SLEEP=30 "$script" prompt s1 w1:p1)
check "17 read deadline" jq -e '.error == "timed out: reading the reply"' <<<"$out" ||
  printf '  got: %.200s\n' "$out"

reset
out=$(printf hi | FAKE_PROMPT_RC=124 "$script" prompt s1 w1:p1)
check "18 prompt wait timeout" jq -e '.ok == true and .status == "timeout"' <<<"$out" ||
  printf '  got: %.200s\n' "$out"

reset
out=$(FAKE_SSH_RUN=1 FAKE_SSH_SLEEP=30 "$script" --host razer delete s1)
check "19 remote action deadline" jq -e '.error == "timed out: delete on razer"' <<<"$out" ||
  printf '  got: %.200s\n' "$out"

reset
out=$("$script" open s1)
check "20 no window launches" jq -e '.ok == true' <<<"$out" ||
  printf '  got: %.200s\n' "$out"

reset
start=$SECONDS
out=$(FAKE_CLIENTS_SLEEP=30 "$script" open s1)
took=$((SECONDS - start))
# shellcheck disable=SC2016 # $took is a jq variable
check "21 slow window lookup launches" jq -e --argjson took "$took" \
  '.ok == true and $took < 5' <<<"$out" ||
  printf '  took %ss, got: %.200s\n' "$took" "$out"

reset
out=$(printf hi | FAKE_SCREEN_BYTES=200000 "$script" prompt s1 w1:p1)
check "22 long screen intact" jq -e '.ok == true and (.output | length) == 200000' <<<"$out" ||
  printf '  output length: %s\n' "$(jq -r '.output | length' <<<"$out")"

reset
out=$(printf hi | FAKE_SCREEN_BYTES=$((2 * 1024 * 1024 - 1)) FAKE_SCREEN_SUFFIX=é \
  "$script" prompt s1 w1:p1)
check "23 split UTF-8 screen" jq -e '.ok == true and (.output | endswith("\ufffd"))' <<<"$out" ||
  printf '  got: %.200s\n' "$out"

reset
start=$SECONDS
out=$(FAKE_SSH_RUN=1 HERDR_TEST_NEW_DEADLINE=9 "$script" --host razer new fresh /tmp)
took=$((SECONDS - start))
# The existence check is one `session list`; the deadline loop must add more.
polls=$(grep -c '^herdr session list --json$' "$FAKE_LOG" || true)
# shellcheck disable=SC2016 # $took and $polls are jq variables
check "24 remote new deadline" jq -e --argjson took "$took" --argjson polls "$polls" \
  '.error == "session started, but razer never reported it running" and $took < 14 and $polls >= 2' <<<"$out" ||
  printf '  took %ss, %s polls, got: %.200s\n' "$took" "$polls" "$out"

reset
out=$(FAKE_LIST_SLEEP=30 "$script" new fresh)
check "25 name check deadline" jq -e '.error == "timed out: checking the name"' <<<"$out" ||
  printf '  got: %.200s\n' "$out"

reset
out=$(FAKE_LIST_SLEEP=30 "$script" kill s1)
check "26 socket lookup deadline" jq -e '.error == "timed out: finding the server"' <<<"$out" ||
  printf '  got: %.200s\n' "$out"

reset
out=$(FAKE_LIST_SLEEP=30 "$script" delete s1)
check "27 delete unaffected by list" jq -e '.ok == true' <<<"$out" ||
  printf '  got: %.200s\n' "$out"

# Step 2: snapshot projection is isolated per session, and listing is bounded.
# shellcheck disable=SC2089 # literal JSON is passed through the environment
three='[{"name":"a","running":true},{"name":"b","running":true},{"name":"c","running":true}]'
for field in agents workspaces tabs; do
  reset
  export FAKE_SESSIONS=$three
  case $field in
    agents) export FAKE_SNAPSHOT_BODY_b='{"result":{"snapshot":{"agents":"bad","workspaces":[],"tabs":[]}}}' ;;
    workspaces) export FAKE_SNAPSHOT_BODY_b='{"result":{"snapshot":{"agents":[],"workspaces":"bad","tabs":[]}}}' ;;
    tabs) export FAKE_SNAPSHOT_BODY_b='{"result":{"snapshot":{"agents":[],"workspaces":[],"tabs":7}}}' ;;
  esac
  out=$("$script" list)
  check "28 malformed $field isolated" jq -e \
    '[.sessions[] | .readable] == [true,false,true]
     and [.sessions[] | .agents] == [1,0,1]' <<<"$out" ||
    printf '  got: %.200s\n' "$out"
done

reset
export FAKE_SNAPSHOT_BODY_s1='{"result":{"snapshot":{"agents":[{"terminal_title":7,"state_change_seq":"12","pane_id":"w1:p1"}],"workspaces":[],"tabs":[]}}}'
out=$("$script" list)
check "29 coerced title and sequence" jq -e \
  '.sessions[0].agentList[0] | .title == "7" and .seq == 12' <<<"$out" ||
  printf '  got: %.200s\n' "$out"

reset
export FAKE_SESSIONS=$three FAKE_SNAPSHOT_SLEEP_a=1.5 \
  FAKE_SNAPSHOT_SLEEP_b=1.5 FAKE_SNAPSHOT_SLEEP_c=1.5
start=$(date +%s%N)
out=$("$script" list)
took=$(( ($(date +%s%N) - start) / 1000000 ))
# shellcheck disable=SC2016 # $took is a jq variable
check "30 snapshots run together" jq -e --argjson took "$took" \
  '.sessions | length == 3' <<<"$out" &&
  check "30 snapshots under 3 seconds" test "$took" -lt 3000 ||
  printf '  took %sms, got: %.200s\n' "$took" "$out"

reset
FAKE_SESSIONS=$(jq -nc '[range(12) | {name: ("s" + tostring), running: true}]')
export FAKE_SNAPSHOT_SLEEP=30
start=$(date +%s%N)
out=$("$script" list)
took=$(( ($(date +%s%N) - start) / 1000000 ))
check "31 twelve wedged bounded" jq -e \
  '(.sessions | length) == 12 and ([.sessions[] | select(.readable == false)] | length) >= 8' <<<"$out" &&
  check "31 twelve wedged under 8 seconds" test "$took" -lt 8000 ||
  printf '  took %sms, got: %.200s\n' "$took" "$out"

reset
export FAKE_SESSIONS=$three
export FAKE_SNAPSHOT_BODY_a='bad' FAKE_SNAPSHOT_BODY_b='bad' FAKE_SNAPSHOT_BODY_c='bad'
out=$("$script" list)
check "32 all snapshots fail" jq -e \
  '.ok == true and [.sessions[] | .readable] == [false,false,false]' <<<"$out" ||
  printf '  got: %.200s\n' "$out"

reset
export FAKE_SESSIONS='[]'
out=$("$script" list)
check "33 no running sessions" jq -e '.ok == true and .sessions == []' <<<"$out" ||
  printf '  got: %.200s\n' "$out"

reset
export FAKE_SNAPSHOT_BODY_s1='{"result":{"snapshot":{"agents":[{"agent_status":"idle","pane_id":"w1:p1"}],"workspaces":[],"tabs":[]}}}'
out=$("$script" list)
check "34 untitled agent" jq -e \
  '.sessions[0].agentList[0].title == "untitled agent"' <<<"$out" ||
  printf '  got: %.200s\n' "$out"

reset
export FAKE_AGENTS
FAKE_AGENTS=$(jq -nc '[range(501) | {agent_status:"blocked", pane_id:"w1:p1", terminal_title:"agent"}]')
out=$("$script" list)
check "35 counts follow shown agents" jq -e \
  '.sessions[0] | .agents == 500 and .blocked == 500
   and .hiddenAgents == 1 and (.agentList | length) == 500' <<<"$out" ||
  printf '  got: %.200s\n' "$out"

reset
FAKE_SESSIONS=$(jq -nc '[range(1;202) | {name: ("s" + (tostring | ("000" + .)[-3:])), running:true}]')
out=$("$script" list)
check "36 session display cap" jq -e \
  '.sessions | length == 200' <<<"$out" &&
  check "36 hidden session count" jq -e '.hidden == 1' <<<"$out" ||
  printf '  got: %.200s\n' "$out"
out=$("$script" new s201)
check "36 hidden name still exists" jq -e \
  '.error == "a session called s201 already exists"' <<<"$out" ||
  printf '  got: %.200s\n' "$out"

reset
out=$(FAKE_SNAPSHOT_BYTES=$((2 * 1024 * 1024)) "$script" list)
check "37 oversized snapshot unreadable" jq -e \
  '.sessions[0].readable == false' <<<"$out" ||
  printf '  got: %.200s\n' "$out"

reset
"$script" demo on >/dev/null
out=$("$script" --host razer list)
"$script" demo off >/dev/null
check "38 demo remote list" jq -e \
  '.ok == true and .sessions == []' <<<"$out" ||
  printf '  got: %.200s\n' "$out"

reset
out=$("$script" list)
check "39 no run directory left" test -z "$(find "$XDG_RUNTIME_DIR" -maxdepth 1 -name 'nixarchy-herdr.*' -print)" ||
  printf '  got: %.200s\n' "$out"

reset
export FAKE_SESSIONS=$three FAKE_SNAPSHOT_SLEEP_a=30 \
  FAKE_SNAPSHOT_SLEEP_b=30 FAKE_SNAPSHOT_SLEEP_c=30
"$script" list >/dev/null 2>&1 &
pid=$!
for ((i = 0; i < 50; i++)); do
  [[ -n $(find "$XDG_RUNTIME_DIR" -maxdepth 1 -name 'nixarchy-herdr.*' -print) ]] &&
    grep -q '^snapshot-pid ' "$FAKE_LOG" && break
  sleep 0.05
done
kill -TERM "$pid" 2>/dev/null || true
wait "$pid" 2>/dev/null || true
check "40 TERM removes run directory" test -z \
  "$(find "$XDG_RUNTIME_DIR" -maxdepth 1 -name 'nixarchy-herdr.*' -print)"
# A short grace only: a survivor would otherwise end by its own 2 s limit.
for ((i = 0; i < 3; i++)); do
  surviving=$(awk '$1 == "snapshot-pid" { print $3 }' "$FAKE_LOG" |
    while read -r child; do kill -0 "$child" 2>/dev/null && printf '%s\n' "$child"; done)
  [[ -n $surviving ]] || break
  sleep 0.1
done
check "40 TERM leaves no snapshot child" test -z "$surviving"

# Step 3: socket ownership and process identity are checked before signalling.
reset
export FAKE_SESSIONS='[{"name":"s1","running":true,"socket_path":"/path"}]'
export FAKE_SS_LINES='u_str LISTEN 0 4096 /path 123 * 0 users:(("x",pid=100,fd=3),("herdr",pid=101,fd=4))'
mkdir -p "$FAKE_PROC_DIR/100"
printf 'x\n' > "$FAKE_PROC_DIR/100/comm"
fake_server 101 100
out=$(BASH_ENV="$tmp/disable-kill" HERDR_TEST_PROC="$FAKE_PROC_DIR" "$script" kill s1)
check "41 two owners signal herdr" jq -e '.ok == true' <<<"$out" &&
  check "41 only server signalled" test "$(cat "$FAKE_KILL_LOG")" = '-TERM 101' ||
  printf '  got: %.200s, signals: %s\n' "$out" "$(cat "$FAKE_KILL_LOG")"

reset
export FAKE_SESSIONS='[{"name":"s1","running":true,"socket_path":"/path"}]'
export FAKE_SS_LINES='u_str LISTEN 0 4096 /path-other 123 * 0 users:(("herdr",pid=101,fd=4))'
fake_server 101 100
out=$(BASH_ENV="$tmp/disable-kill" HERDR_TEST_PROC="$FAKE_PROC_DIR" "$script" kill s1)
check "42 socket prefix is not a match" jq -e \
  '.error == "no running server for that session"' <<<"$out" &&
  check "42 prefix never signalled" test ! -s "$FAKE_KILL_LOG" ||
  printf '  got: %.200s, signals: %s\n' "$out" "$(cat "$FAKE_KILL_LOG")"

reset
export FAKE_SESSIONS='[{"name":"s1","running":true,"socket_path":"/path"}]'
export FAKE_SS_LINES='u_str LISTEN 0 4096 /path 123 * 0 users:(("herdr",pid=101,fd=4))'
fake_server 101 100
mv "$FAKE_PROC_DIR/101/stat" "$FAKE_PROC_DIR/101/stat-old"
mkfifo "$FAKE_PROC_DIR/101/stat"
(fake_stat 101 100 > "$FAKE_PROC_DIR/101/stat";
 sleep 0.2;
 fake_stat 101 200 > "$FAKE_PROC_DIR/101/stat") &
writer=$!
out=$(timeout 5 env BASH_ENV="$tmp/disable-kill" HERDR_TEST_PROC="$FAKE_PROC_DIR" "$script" kill s1)
kill "$writer" 2>/dev/null || true
wait "$writer" 2>/dev/null || true
unlink "$FAKE_PROC_DIR/101/stat"
mv "$FAKE_PROC_DIR/101/stat-old" "$FAKE_PROC_DIR/101/stat"
check "43 PID changed before TERM" jq -e '.ok == true' <<<"$out" &&
  check "43 changed PID not signalled" test ! -s "$FAKE_KILL_LOG" ||
  printf '  got: %.200s, signals: %s\n' "$out" "$(cat "$FAKE_KILL_LOG")"

reset
export FAKE_SESSIONS='[{"name":"s1","running":true,"socket_path":"/path"}]'
export FAKE_SS_LINES='u_str LISTEN 0 4096 /path 123 * 0 users:(("herdr",pid=101,fd=4))'
fake_server 101 100
export FAKE_TERM_STICKS=1
FAKE_CHANGE_START_ON_TERM=$(fake_stat 101 200)
export FAKE_CHANGE_START_ON_TERM
out=$(BASH_ENV="$tmp/disable-kill" HERDR_TEST_PROC="$FAKE_PROC_DIR" "$script" kill s1)
check "44 PID changed before KILL" jq -e '.ok == true' <<<"$out" &&
  check "44 no KILL after PID change" test "$(cat "$FAKE_KILL_LOG")" = '-TERM 101' ||
  printf '  got: %.200s, signals: %s\n' "$out" "$(cat "$FAKE_KILL_LOG")"

reset
export FAKE_SESSIONS='[{"name":"s1","running":true,"socket_path":"/path"}]'
export FAKE_SS_LINES='u_str LISTEN 0 4096 /path 123 * 0 users:(("herdr",pid=101,fd=4))'
fake_server 101 100
fake_stat 101 100 'x) y' > "$FAKE_PROC_DIR/101/stat"
out=$(BASH_ENV="$tmp/disable-kill" HERDR_TEST_PROC="$FAKE_PROC_DIR" "$script" kill s1)
check "45 stat comm has close parenthesis" jq -e '.ok == true' <<<"$out" &&
  check "45 odd comm server signalled" test "$(cat "$FAKE_KILL_LOG")" = '-TERM 101' ||
  printf '  got: %.200s, signals: %s\n' "$out" "$(cat "$FAKE_KILL_LOG")"

reset
export FAKE_SESSIONS='[{"name":"s1","running":true,"socket_path":"/path"}]'
export FAKE_SS_LINES='u_str LISTEN 0 4096 /path 123 * 0 users:(("herdr",pid=101,fd=4))'
fake_server 101 100
export FAKE_TERM_STICKS=1
out=$(BASH_ENV="$tmp/disable-kill" HERDR_TEST_PROC="$FAKE_PROC_DIR" "$script" kill s1)
check "45b wedged server needs KILL" jq -e '.ok == true' <<<"$out" &&
  check "45b signals original server twice" test \
    "$(cat "$FAKE_KILL_LOG")" = $'-TERM 101\n-KILL 101' ||
  printf '  got: %.200s, signals: %s\n' "$out" "$(cat "$FAKE_KILL_LOG")"

# Command-line verbs are not window clients; attach and named flags are.
reset
fake_client herdr agent prompt w1:p1 x
fake_windows "${bg[-1]}" 1
out=$("$script" list)
stop_bg
check "46 prompt is not a window" jq -e '.sessions[0].windowAddress == ""' <<<"$out"

reset
fake_client herdr session list
fake_windows "${bg[-1]}" 1
out=$("$script" list)
stop_bg
check "47 list is not a window" jq -e '.sessions[0].windowAddress == ""' <<<"$out"

reset
export FAKE_SESSIONS='[{"name":"foo","running":true}]'
fake_client herdr --session=foo
fake_windows "${bg[-1]}" 1
out=$("$script" list)
stop_bg
check "48 named flag is a window" jq -e '.sessions[0].windowAddress == "0x10"' <<<"$out"

reset
export FAKE_SESSIONS='[{"name":"foo","running":true}]'
fake_client herdr session attach foo
fake_windows "${bg[-1]}" 1
out=$("$script" list)
stop_bg
check "49 attach is a window" jq -e '.sessions[0].windowAddress == "0x10"' <<<"$out"

reset
out=$(FAKE_FOOT_RC=1 "$script" open s1)
check "50 launcher failure" jq -e '.error == "the terminal exited at once"' <<<"$out"

reset
out=$(FAKE_DISPATCH_RC=1 "$script" open 4)
check "51 dispatch failure" jq -e '.error == "could not focus the window"' <<<"$out"

reset
FAKE_SSH_RUN=1 FAKE_SSH_SLEEP=30 "$script" --host razer list >/dev/null 2>&1 &
pid=$!
ssh_pid=""
for ((i = 0; i < 50; i++)); do
  ssh_pid=$(awk '$1 == "ssh-pid" { print $2; exit }' "$FAKE_LOG")
  [[ -n $ssh_pid ]] && break
  sleep 0.05
done
kill -TERM "$pid" 2>/dev/null || true
wait "$pid" 2>/dev/null || true
check "52 remote list run directory removed" test -z \
  "$(find "$XDG_RUNTIME_DIR" -maxdepth 1 -name 'nixarchy-herdr.*' -print)"
check "52 remote ssh child stopped" test -n "$ssh_pid" &&
  check "52 remote ssh child gone" test ! -e "/proc/$ssh_pid" ||
  printf '  ssh pid %s still exists\n' "${ssh_pid:-none}"

# The launcher gets the caller's umask, including through the uwsm wrapper.
reset
out=$(umask 022; "$script" open s1)
check "53 terminal inherits umask" grep -qFx 'umask-seen 0022' "$FAKE_LOG"
check "53 uwsm wrapper used" grep -qFx 'uwsm-launched' "$FAKE_LOG"
check "53 immediate success" jq -e '.ok == true' <<<"$out"

# A terminal still running after the launch check succeeds. Kill the fake by
# its logged PID because show_session disowns it.
reset
out=$(umask 022; FAKE_TERM_SLEEP=5 "$script" open s1)
term_pid=$(awk '$1 == "term-pid" { print $2; exit }' "$FAKE_LOG")
check "54 live terminal succeeds" jq -e '.ok == true' <<<"$out"
check "54 live terminal inherits umask" grep -qFx 'umask-seen 0022' "$FAKE_LOG"
check "54 terminal still alive" test -n "$term_pid" &&
  check "54 terminal process running" kill -0 "$term_pid"
[[ -z $term_pid ]] || kill "$term_pid" 2>/dev/null || true

reset
out=$(FAKE_FOOT_RC=0 "$script" open s1)
check "55 immediate zero succeeds" jq -e '.ok == true' <<<"$out"

reset
out=$(FAKE_FOOT_RC=1 "$script" open s1)
check "56 immediate failure reported" jq -e '.error == "the terminal exited at once"' <<<"$out"

# Its cache and run files still use the script's private umask.
reset
rm -rf -- "$cache"
out=$(umask 022; "$script" demo on)
check "57 demo cache mode" test "$(stat -c %a "$cache")" = 700
check "57 demo file mode" test "$(stat -c %a "$cache/demo")" = 600
check "57 demo enabled" jq -e '.ok == true' <<<"$out"
"$script" demo off >/dev/null

reset
# A slow snapshot, not a slow session list: snapshot jobs are tracked, so the
# TERM below reaches their whole tree and nothing outlives the case.
(umask 022; exec env FAKE_SNAPSHOT_SLEEP_s1=30 "$script" list >/dev/null 2>&1) &
pid=$!
run_dir=""
for ((i = 0; i < 50; i++)); do
  run_dir=$(find "$XDG_RUNTIME_DIR" -maxdepth 1 -name 'nixarchy-herdr.*' -print -quit)
  [[ -z $run_dir ]] || break
  sleep 0.05
done
check "58 run directory created" test -n "$run_dir"
[[ -z $run_dir ]] || check "58 run directory mode" test "$(stat -c %a "$run_dir")" = 700
kill -TERM "$pid" 2>/dev/null || true
wait "$pid" 2>/dev/null || true
check "58 run directory removed" test -z \
  "$(find "$XDG_RUNTIME_DIR" -maxdepth 1 -name 'nixarchy-herdr.*' -print)"
surviving=$(awk '$1 == "snapshot-pid" { print $3 }' "$FAKE_LOG" |
  while read -r child; do kill -0 "$child" 2>/dev/null && printf '%s\n' "$child"; done)
check "58 no snapshot child left" test -z "$surviving"

# App rows come from hc's snapshot. Shells can carry a space label and be
# killed with a parent, but do not become agents without a live status.
reset
FAKE_HC_SNAPSHOT='{"seq":1,"terminals":[
  {"address":"t1","state":"live","status":null,"parent":null,"die_with_parent":false,"labels":{"herdr.space":"sp1","where":"renamed / Team / Work"},"title":"shell","argv":[],"status_ms":0},
  {"address":"t2","state":"live","status":{"state":"done","kind":null},"parent":"t1","die_with_parent":true,"labels":{"where":"renamed / Team / Work"},"title":"agent","argv":[],"turn":2,"status_ms":5},
  {"address":"t3","state":"live","status":{"state":"blocked","kind":"question"},"parent":"t2","die_with_parent":true,"labels":{},"title":"child","argv":[],"status_ms":6},
  {"address":"t4","state":"live","status":{"state":"working","kind":null},"parent":"t2","die_with_parent":false,"labels":{},"title":"other","argv":[],"status_ms":7},
  {"address":"razer/t2","state":"live","status":{"state":"working","kind":null},"parent":"t1","die_with_parent":true,"labels":{"herdr.space":"sp1","where":"remote / Tab"},"title":"remote","argv":[],"status_ms":8},
  {"address":"razer/t1","state":"finished","status":{"state":"done","kind":null},"parent":null,"die_with_parent":false,"labels":{},"title":"old","argv":[],"status_ms":9},
  {"address":"t5","state":"live","status":{"state":"idle","kind":null},"parent":"missing","die_with_parent":true,"labels":{},"title":"orphan","argv":[],"status_ms":10}]}'
FAKE_HC_SNAPSHOT=$(printf '%s' "$FAKE_HC_SNAPSHOT" | jq -c .)
export FAKE_APP_LS='{"spaces":[{"id":"sp1","name":"new","machine":null,"tabs":[{"id":"tb1","name":"Work","terminals":[{"terminal":"t2","pane":"p1","status":"idle"}]}]}]}'
export FAKE_HC_MACHINES='{"machines":[{"name":"razer","state":"connected"}]}'
printf '{"attention":{"t2":{"word":"done","seen":true}}}' > "$HOME/.config/herdr-app/view.json"
out=$("$script" app-list)
check "59 app grouping and cascade" jq -e '
  .ok and .windowOpen == true and .machines == [] and (.sessions | length) == 2 and
  (.sessions | all(.host == "")) and
  ([.sessions[].agentList[].pane] | sort) == ["t2","t3","t4","t5"] and
  (.sessions[] | select(.spaceId == "sp1") | .name == "renamed / Team" and
   .agentList[0].tab == "Work" and .agentList[0].status == "idle" and
   .agentList[0].cascadeKey == "t3" and .agentList[0].cascade[0].title == "child") and
  (.sessions[] | select(.spaceId == "_background") | .name == "background")' <<<"$out" ||
  printf '  got: %.500s\n' "$out"
check "59 producer stopped" test -z "$(awk '$1 == "hc-pid" && $3 == "events" {print $2}' "$FAKE_LOG" |
  while read -r child; do kill -0 "$child" 2>/dev/null && printf '%s\n' "$child"; done)"
out=$("$script" app-list --remote)
check "60 app remote and machines" jq -e '
  .machines == [{"name":"razer","state":"connected"}] and
  ([.sessions[].host] | index("razer")) != null and
  ([.sessions[].agentList[].pane] | unique | length) == 5 and
  (.sessions[] | select(.host == "razer") | .spaceId == "sp1")' <<<"$out" ||
  printf '  got: %.500s\n' "$out"
out=$(FAKE_APP_LS_FAIL=refused "$script" app-list)
check "60 no seen label falls back to attention" jq -e '
  .windowOpen == false and
  ([.sessions[].agentList[] | select(.pane == "t2")][0].status == "idle")' <<<"$out"
base_snapshot=$FAKE_HC_SNAPSHOT
FAKE_HC_SNAPSHOT=$(jq -c '(.terminals[] | select(.address == "t2")) |=
  (.status.state = "idle" | .turn = 4 | .labels["herdr.seen"] = "3")' <<<"$base_snapshot")
out=$(FAKE_APP_LS_FAIL=refused "$script" app-list)
check "60 unseen idle turn is done" jq -e '
  ([.sessions[].agentList[] | select(.pane == "t2")][0].status == "done")' <<<"$out"
out=$("$script" app-list)
check "60 open window status takes precedence" jq -e '
  .windowOpen == true and
  ([.sessions[].agentList[] | select(.pane == "t2")][0].status == "idle")' <<<"$out"
FAKE_HC_SNAPSHOT=$(jq -c '(.terminals[] | select(.address == "t2")) |=
  (.turn = 4 | .labels["herdr.seen"] = "4")' <<<"$base_snapshot")
printf '{"attention":{"t2":{"word":"done","seen":false}}}' > "$HOME/.config/herdr-app/view.json"
out=$(FAKE_APP_LS_FAIL=refused "$script" app-list)
check "60 seen label wins over unseen attention" jq -e '
  ([.sessions[].agentList[] | select(.pane == "t2")][0].status == "idle")' <<<"$out"
printf '{"attention":{"t2":{"word":"done","seen":true}}}' > "$HOME/.config/herdr-app/view.json"
FAKE_HC_SNAPSHOT=$(jq -c '(.terminals[] | select(.address == "t2")) |=
  (.labels["herdr.seen"] = "invalid")' <<<"$base_snapshot")
out=$(FAKE_APP_LS_FAIL=refused "$script" app-list)
check "60 invalid seen label falls back to attention" jq -e '
  ([.sessions[].agentList[] | select(.pane == "t2")][0].status == "idle")' <<<"$out"
FAKE_HC_SNAPSHOT=$base_snapshot
FAKE_HC_SNAPSHOT=$(jq -c '.terminals += [
  {address:"t6",state:"live",status:{state:"error",kind:null},parent:null,
   die_with_parent:false,labels:{"herdr.space":"sp2","where":"renamed / Team / Work"},
   title:"duplicate",argv:[],status_ms:11},
  {address:"razer/t6",state:"live",status:{state:"idle",kind:null},parent:"t1",
   die_with_parent:true,labels:{},title:"remote orphan",argv:[],status_ms:12},
  {address:"razer/t4",state:"live",status:{state:"error",kind:null},parent:null,
   die_with_parent:false,labels:{"herdr.space":"sp2"},title:"remote error",argv:[],status_ms:14},
  {address:"t0",state:"live",status:null,parent:"t2",die_with_parent:true,
   labels:{},title:"child shell",argv:[],status_ms:0},
  {address:"t8",state:"live",status:{state:"working",kind:null},parent:"t0",
   die_with_parent:true,labels:{},title:"great grandchild",argv:[],status_ms:13}]' \
  <<<"$FAKE_HC_SNAPSHOT")
out=$("$script" app-list --remote)
check "60 duplicate names and deep cascade" jq -e '
  ([.sessions[] | select(.host == "" and .name == "renamed / Team")] | length) == 2 and
  ([.sessions[] | select(.host == "" and .spaceId == "sp2")][0].agentList[0].status == "error") and
  ([.sessions[] | select(.host == "razer" and .spaceId == "sp2")][0].agentList[0].pane == "razer/t4") and
  ([.sessions[] | select(.host == "razer" and .spaceId == "_background")][0].agentList[0].pane == "razer/t6") and
  ([.sessions[].agentList[] | select(.pane == "t2")][0].cascadeKey == "t0,t3,t8")' <<<"$out" ||
  printf '  got: %.500s\n' "$out"
out=$(FAKE_APP_LS_FAIL=refused "$script" app-list)
check "60 closed error counts as blocked without remote" jq -e '
  .windowOpen == false and ([.sessions[].blocked] | add) == 2 and
  ([.sessions[] | select(.spaceId == "sp2")][0] |
   .blocked == 1 and .agentList[0].status == "error") and
  ([.sessions[].agentList[].pane] | index("razer/t4")) == null and
  ([.sessions[].host] | all(. == ""))' <<<"$out"
out=$(FAKE_APP_LS='{"spaces":[{"id":"sp2","machine":null,"tabs":[{"terminals":[{"terminal":"t6","status":"blocked"}]}]}]}' \
  "$script" app-list)
check "60 open error reported blocked counts as blocked without remote" jq -e '
  .windowOpen == true and ([.sessions[].blocked] | add) == 2 and
  ([.sessions[] | select(.spaceId == "sp2")][0] |
   .blocked == 1 and .agentList[0].status == "blocked") and
  ([.sessions[].agentList[].pane] | index("razer/t4")) == null' <<<"$out"
FAKE_HC_SNAPSHOT=$(jq -c '(.terminals[] | select(.address == "t1") | .labels.where) = "new / Tab"' \
  <<<"$FAKE_HC_SNAPSHOT")
out=$("$script" app-list)
check "60 rename preserves space identity" jq -e '
  ([.sessions[] | select(.spaceId == "sp1")][0] |
   .name == "new" and .agentList[0].pane == "t2")' <<<"$out"

reset
FAKE_HC_SNAPSHOT=$(jq -nc '
  {seq:1, terminals:
    ([range(500) | {address: ("t" + (tostring | ("000" + .)[-3:])),
      state:"live", status:{state:"working",kind:null}, parent:null,
      die_with_parent:false, labels:{"herdr.space":"sp","where":"many / Tab"},
      title:"agent", argv:[], status_ms:1}]
     + [{address:"tzz",state:"live",status:{state:"working",kind:null},
         parent:"t000",die_with_parent:true,labels:{"herdr.space":"sp","where":"many / Tab"},
         title:"tail",argv:[],status_ms:1}])}')
out=$("$script" app-list)
check "60 cap keeps hidden descendant in cascade" jq -e '
  .sessions[0].agents == 500 and .sessions[0].working == 500 and
  .sessions[0].hiddenAgents == 1 and
  .sessions[0].agentList[0].cascadeKey == "tzz"' <<<"$out" ||
  printf '  got: %.500s\n' "$out"

reset
export FAKE_HC_SNAPSHOT='{"seq":1,"terminals":[]}'
out=$(FAKE_APP_LS_FAIL=refused "$script" app-list)
check "61 closed window" jq -e '.windowOpen == false' <<<"$out"
out=$(FAKE_APP_LS_FAIL=other "$script" app-list)
check "62 uncertain window" jq -e '.windowOpen == null' <<<"$out"
out=$(FAKE_HC_SNAPSHOT='bad' "$script" app-list)
check "63 malformed snapshot" jq -e '.error == "could not read herdr-core"' <<<"$out"

reset
marker="hc-events-sleeper-$BASHPID"
start=$(date +%s%N)
out=$(FAKE_HC_SLEEP_AFTER_SNAPSHOT=5 FAKE_HC_SLEEP_MARKER="$marker" "$script" app-list)
took=$(( ($(date +%s%N) - start) / 1000000 ))
hc_pid=$(awk '$1 == "hc-pid" && $3 == "events" {print $2; exit}' "$FAKE_LOG")
[[ -z $hc_pid ]] || bg+=("$hc_pid")
check "63 first snapshot line returns promptly" jq -e '.ok == true and .sessions == []' <<<"$out"
check "63 first snapshot line under 1 second" test "$took" -lt 1000
check "63 no orphan snapshot sleeper" test -z "$(pgrep -f "$marker" || true)"
stop_bg

reset
# A bare head -n 1 must allocate the 64 MiB line and fail under this limit.
out=$( (ulimit -v 98304; FAKE_HC_SNAPSHOT_BYTES=67108864 "$script" app-list) 2>"$tmp/oversized.err")
check "64 oversized snapshot within memory limit" jq -e '.error == "could not read herdr-core"' <<<"$out"
# Only an allocation failure counts; CI shells may print unrelated job notices.
# shellcheck disable=SC2016 # $1 expands in the inner bash
check "64 oversized snapshot without allocation failure" \
  bash -c '! grep -qiE "memory|alloc|cannot allocate|killed" "$1"' _ "$tmp/oversized.err"

mkdir -p "$tmp/only-jq"
ln -s "$(command -v jq)" "$tmp/only-jq/jq"
ln -s "$(command -v cat)" "$tmp/only-jq/cat"
ln -s "$(command -v readlink)" "$tmp/only-jq/readlink"
out=$(PATH="$tmp/only-jq" "$script" list)
check "65 classic list without herdr" jq -e '.ok == true and .sessions == []' <<<"$out"
out=$(PATH="$tmp/only-jq" "$script" app-list)
check "66 app list without hc" jq -e '.error == "could not read herdr-core"' <<<"$out"
"$script" demo on >/dev/null
out=$("$script" app-list)
check "67 app demo" jq -e '.sessions[0].kind == "app" and .sessions[0].agentList[0].pane == "t1"' <<<"$out"
"$script" demo off >/dev/null

reset
out=$(printf '%s' $'-first\nsecond' | "$script" app-prompt t1 --force)
mapfile -d '' -t send_args < "$FAKE_HC_ARGS.send"
check "68 prompt keeps text and force" test "${send_args[0]} ${send_args[1]} ${send_args[2]} ${send_args[3]} ${send_args[4]}" = \
  'send --json --wait --force --'
check "68 prompt text is one argument" test "${send_args[5]}" = t1 &&
  check "68 prompt multiline intact" test "${send_args[6]}" = $'-first\nsecond'
check "68 prompt maps status and read" jq -e '.ok and .status == "idle" and .output == "screen\n"' <<<"$out"
out=$(printf hi | "$script" app-prompt razer/t1)
mapfile -d '' -t send_args < "$FAKE_HC_ARGS.send"
check "69 prompt without force" test "${send_args[3]}" = --
check "69 remote address through hc" test "${send_args[4]}" = razer/t1

for reason in status exit timeout output not_started; do
  reset
  FAKE_HC_SEND_OUT=$(jq -nc --arg reason "$reason" \
    '{started:true,status:"working",turn:1,wait:{reason:$reason,ended:true,status:"blocked",exit_code:0}}')
  out=$(printf hi | "$script" app-prompt t1)
  if [[ $reason == not_started ]]; then
    check "70 $reason" jq -e '.ok == false and .error == "the agent did not start the turn"' <<<"$out"
  else
    want=$reason
    [[ $reason != status && $reason != exit ]] || want=blocked
    # shellcheck disable=SC2016 # $want is a jq variable
    check "70 $reason" jq -e --arg want "$want" '.ok and .status == $want' <<<"$out"
  fi
done

for outcome in stopped exited still_working unknown; do
  reset
  FAKE_HC_INTERRUPT_OUT=$(jq -nc --arg outcome "$outcome" '{key:"t1",outcome:$outcome}')
  out=$("$script" app-interrupt t1)
  case $outcome in
    still_working) want='still working' ;;
    unknown) want="it doesn't report status" ;;
    *) want='' ;;
  esac
  # shellcheck disable=SC2016 # $note is a jq variable
  check "71 interrupt $outcome" jq -e --arg note "$want" '.ok and (.note // "") == $note' <<<"$out"
done

for rc in 3 9 11 124; do
  reset
  out=$(printf hi | FAKE_HC_SEND_RC=$rc "$script" app-prompt t1)
  if [[ $rc == 124 ]]; then want='timed out: prompt'; else want='hc send refused'; fi
  # shellcheck disable=SC2016 # $want is a jq variable
  check "72 hc exit $rc" jq -e --arg want "$want" '.error == $want' <<<"$out"
done

reset
FAKE_HC_SEND_SLEEP=30 "$script" app-prompt t1 <<<hi >/dev/null &
prompt_script_pid=$!
send_pid=""
for ((i = 0; i < 50; i++)); do
  send_pid=$(awk '$1 == "hc-pid" && $3 == "send" {print $2; exit}' "$FAKE_LOG")
  [[ -n $send_pid ]] && break
  sleep 0.05
done
kill -TERM "$prompt_script_pid" 2>/dev/null || true
wait "$prompt_script_pid" 2>/dev/null || true
check "72 cancelled hc send stopped" test -n "$send_pid" &&
  check "72 cancelled hc child gone" test ! -e "/proc/$send_pid"

reset
FAKE_HC_SNAPSHOT=$(jq -nc '{seq:1,terminals:[
  {address:"t1",state:"live",status:{state:"idle",kind:null},parent:null,
   die_with_parent:false,labels:{"herdr.space":"sp"},title:"root",argv:[],status_ms:1},
  {address:"t2",state:"live",status:null,parent:"t1",die_with_parent:true,
   labels:{},title:"child",argv:[],status_ms:0}]}')
out=$("$script" app-kill t1 '')
check "73 changed cascade" jq -e '.ok == false and .changed and .cascadeKey == "t2" and .cascade[0].title == "child"' <<<"$out"
check "73 stale key never kills" test -z "$(grep -E '^hc-call kill$' "$FAKE_LOG")"
out=$("$script" app-kill t1 t2)
check "73 current key kills" jq -e '.ok == true' <<<"$out"
check "73 kill reached hc" grep -Eq '^hc-call kill$' "$FAKE_LOG"

reset
for addr in '-' 't' 'foo!/t1' 'razer/t1234567890' 'razer/t1/extra'; do
  out=$("$script" app-interrupt "$addr")
  check "74 invalid address $addr" jq -e '.ok == false' <<<"$out"
done
out=$("$script" app-kill t1 't2,')
check "74 invalid cascade key" jq -e '.ok == false' <<<"$out"
out=$("$script" app-kill t1)
check "74 missing cascade key" jq -e '.ok == false' <<<"$out"
out=$("$script" --host razer app-interrupt t1)
check "74 app commands are local" jq -e '.ok == false and (.error | contains("locally"))' <<<"$out"

reset
FAKE_APP_LS_FAIL=refused
export FAKE_APP_LS_FAIL
out=$(umask 022; "$script" app-focus t1)
check "75 start and focus" jq -e '.ok == true' <<<"$out"
check "75 started window survives cleanup" test -f "$FAKE_APP_PID_FILE" &&
  check "75 started window alive" kill -0 "$(cat "$FAKE_APP_PID_FILE")"
check "75 focused by address" grep -Eq "dispatch hl.dsp.focus\(\{ window = 'address:0x99' \}\)" "$FAKE_LOG"
check "75 app focus call" grep -Eq '^app-call agent.focus$' "$FAKE_LOG"

# A Nix-wrapped app runs as .herdr-app-wrap (#34, seen on p620 and in the VM):
# the window is still found and raised, not reported missing.
reset
FAKE_APP_LS_FAIL=refused FAKE_APP_COMM=.herdr-app-wrap
export FAKE_APP_LS_FAIL FAKE_APP_COMM
out=$("$script" app-focus t1)
check "75 wrapped app: focus succeeds" jq -e '.ok == true' <<<"$out" || printf '  got: %s\n' "$out"
check "75 wrapped app: raised by address" grep -Eq "dispatch hl.dsp.focus\(\{ window = 'address:0x99' \}\)" "$FAKE_LOG"
FAKE_APP_COMM=other-app
out=$("$script" app-focus t1)
stop_bg
check "75 another program is not the window" jq -e '.ok == false' <<<"$out"

reset
FAKE_APP_LS_FAIL=refused FAKE_APP_DO_ERROR_ONCE='Connection refused'
export FAKE_APP_LS_FAIL FAKE_APP_DO_ERROR_ONCE
out=$("$script" app-focus t1)
check "75 startup focus retries" jq -e '.ok == true' <<<"$out"
check "75 focus attempted twice" test "$(grep -Ec '^app-call agent.focus$' "$FAKE_LOG")" = 2

reset
# Only the fakes and the tools the script needs: no real uwsm-app, hc or
# herdr-app can be found.
mkdir -p "$tmp/bin-no-uwsm"
for t in hc herdr-app hyprctl pgrep setsid; do ln -sf "$tmp/bin/$t" "$tmp/bin-no-uwsm/$t"; done
for t in bash jq cat head tail tr wc sleep timeout rm mkdir mktemp stat chmod env readlink dirname \
  basename sort ln cp mv grep sed awk find date id mkfifo sync uname; do
  p=$(command -v "$t") && ln -sf "$p" "$tmp/bin-no-uwsm/$t"
done
FAKE_APP_LS_FAIL=refused
export FAKE_APP_LS_FAIL
out=$(PATH="$tmp/bin-no-uwsm" "$script" app-focus t1)
check "75 starts without uwsm" jq -e '.ok == true' <<<"$out"
check "75 no uwsm wrapper" test -z "$(grep -E '^uwsm-launched$' "$FAKE_LOG")"

reset
fake_client herdr-app cli
FAKE_APP_PIDS=${bg[-1]}
export FAKE_APP_PIDS FAKE_APP_LS_FAIL=refused
out=$("$script" app-focus t1)
stop_bg
check "76 CLI-only app is not a window" jq -e '.ok == true' <<<"$out"
check "76 CLI-only starts window" grep -Eq "dispatch hl.dsp.focus\(\{ window = 'address:0x99' \}\)" "$FAKE_LOG"

reset
fake_client herdr-app window
FAKE_APP_PIDS=${bg[-1]}
export FAKE_APP_PIDS
fake_windows "${bg[-1]}" 2
out=$("$script" app-focus t1)
stop_bg
check "77 two windows refused" jq -e '.error == "more than one herdr-app window"' <<<"$out"
check "77 no focus action" test -z "$(grep -E '^app-call agent.focus$' "$FAKE_LOG")"

reset
fake_client herdr-app window
FAKE_APP_PIDS=${bg[-1]}
export FAKE_APP_PIDS
fake_windows "${bg[-1]}" 1
FAKE_APP_DO_ERROR='app says no'
export FAKE_APP_DO_ERROR
out=$("$script" app-focus t1)
stop_bg
check "78 app error decoded" jq -e '.error == "app says no"' <<<"$out"

reset
fake_client herdr-app window
FAKE_APP_PIDS=${bg[-1]}
export FAKE_APP_PIDS
fake_windows "${bg[-1]}" 1
out=$("$script" app-new alpha /tmp razer)
mapfile -d '' -t app_args < "$FAKE_APP_ARGS.space.new"
check "79 new all arguments" test "${app_args[*]}" = 'do space.new --name alpha --folder /tmp --machine razer'
check "79 new succeeded" jq -e '.ok == true' <<<"$out"
out=$("$script" app-new alpha '' razer)
mapfile -d '' -t app_args < "$FAKE_APP_ARGS.space.new"
check "79 new empty dir" test "${app_args[*]}" = 'do space.new --name alpha --machine razer'
out=$("$script" app-new alpha /tmp '')
mapfile -d '' -t app_args < "$FAKE_APP_ARGS.space.new"
check "79 new empty machine" test "${app_args[*]}" = 'do space.new --name alpha --folder /tmp'
stop_bg

for args in 'bad/name||' 'ok|relative|' 'ok||bad/name'; do
  IFS='|' read -r name dir machine <<< "$args"
  out=$("$script" app-new "$name" "$dir" "$machine")
  check "80 new invalid $args" jq -e '.ok == false' <<<"$out"
done
out=$("$script" app-new alpha /tmp)
check "80 new requires three arguments" jq -e '.ok == false' <<<"$out"

reset
"$script" demo on >/dev/null
for action in 'app-focus t1' 'app-prompt t1' 'app-interrupt t1' 'app-kill t1 t2' 'app-new alpha /tmp razer'; do
  read -r -a words <<< "$action"
  out=$("$script" "${words[@]}")
  check "81 demo $action" jq -e '.ok == true' <<<"$out"
done
check "81 demo touched no hc" test -z "$(grep -E '^hc-call ' "$FAKE_LOG")"
"$script" demo off >/dev/null

# Review fixes (#22).
reset
FAKE_HC_IDLE=1
export FAKE_HC_IDLE
start=$SECONDS
out=$("$script" app-list)
took=$((SECONDS - start))
# shellcheck disable=SC2016 # $took is a jq variable
check "82 idle core does not slow app-list" jq -e --argjson took "$took" '.ok and $took < 2' <<<"$out" ||
  printf '  took %ss, got: %.200s\n' "$took" "$out"

reset
FAKE_HC_SNAPSHOT=$(jq -nc '{seq:1, terminals:
  ([range(500) | {address: ("t" + tostring), state:"live",
     status:{state:"working",kind:null},
     parent:(if . == 0 then null else "t\(. - 1)" end), die_with_parent:true,
     labels:{"herdr.space":"sp","where":"chain / Tab"}, title:"a", argv:[], status_ms:1}])}')
start=$SECONDS
out=$("$script" app-list)
took=$((SECONDS - start))
# shellcheck disable=SC2016 # $took is a jq variable
check "83 deep chain is fast and capped" jq -e --argjson took "$took" '
  .ok and $took < 5 and
  ([.sessions[].agentList[] | select(.pane == "t0")][0].cascade | length) == 16' <<<"$out" ||
  printf '  took %ss, got: %.200s\n' "$took" "$out"

reset
FAKE_HC_SNAPSHOT=$(jq -nc '{seq:1,terminals:[
  {address:"t1",state:"live",status:null,parent:null,die_with_parent:false,
   labels:{"herdr.space":"sp1","where":"shellname / ShellTab"},title:"shell",argv:[],status_ms:0},
  {address:"t2",state:"live",status:{state:"working",kind:null},parent:"t1",die_with_parent:false,
   labels:{},title:"child",argv:[],status_ms:1},
  {address:"t3",state:"live",status:{state:"working",kind:null},parent:"razer/t9",die_with_parent:false,
   labels:{},title:"cross",argv:[],status_ms:2},
  {address:"razer/t9",state:"live",status:null,parent:null,die_with_parent:false,
   labels:{"herdr.space":"spR","where":"razername / RTab"},title:"r",argv:[],status_ms:0}]}')
out=$("$script" app-list)
check "84 child takes its shell's name and tab" jq -e '
  ([.sessions[] | select(.spaceId == "sp1")][0] | .name == "shellname" and .agentList[0].tab == "ShellTab")' <<<"$out"
check "84 cross-machine ancestor ends the walk" jq -e '
  ([.sessions[] | select(.spaceId == "_background")][0].agentList[0].pane == "t3") and
  ([.sessions[].spaceId] | index("spR")) == null' <<<"$out"

reset
FAKE_HC_SEND_OUT='{"started":true,"status":"working","turn":1,"wait":{"reason":"status","ended":true,"status":"idle","exit_code":0}}'
out=$(printf hi | FAKE_HC_READ_RC=3 "$script" app-prompt t1)
check "85 failed read after send still ok" jq -e '.ok == true and .output == ""' <<<"$out"
out=$(printf hi | FAKE_HC_READ_SLEEP=30 "$script" app-prompt t1)
check "85 timed-out read dies" jq -e '.ok == false and .error == "timed out: read"' <<<"$out"

reset
FAKE_APP_LS_FAIL=refused FAKE_CLIENTS_FAIL=1
export FAKE_APP_LS_FAIL FAKE_CLIENTS_FAIL
fake_client herdr-app window
FAKE_APP_PIDS=${bg[-1]}
export FAKE_APP_PIDS
out=$("$script" app-focus t1)
stop_bg
check "86 failing hyprctl is an error" jq -e '.error == "could not find herdr-app window"' <<<"$out"
check "86 failing hyprctl launches nothing" test ! -e "$FAKE_APP_PID_FILE"
unset FAKE_CLIENTS_FAIL

reset
long=$(jq -nr '[range(400) | "t\(.)"] | join(",")')
out=$("$script" app-kill t1 "$long")
check "87 cascade key of 400 addresses is accepted" jq -e '.error != "not a cascade key"' <<<"$out"

# App config errors from `herdr-app status` (#34). Each case keeps the agents.
app_errors_case() {
  local name=$1 want=$2 out
  out=$("$script" app-list)
  check "$name" jq -e --argjson base "$base_sessions" "
    .ok == true and .windowOpen == true and .sessions == \$base and ($want)" <<<"$out" ||
    printf '  got: %.400s\n' "$out"
}
reset
export FAKE_HC_SNAPSHOT='{"seq":1,"terminals":[{"address":"t2","state":"live","status":{"state":"working","kind":null},"parent":null,"die_with_parent":false,"labels":{"herdr.space":"sp1","where":"api / 1"},"title":"agent","argv":[],"status_ms":5}]}'
base_sessions=$("$script" app-list | jq -c .sessions)
check "88 baseline has the agent" jq -e 'length == 1 and .[0].agentList[0].pane == "t2"' <<<"$base_sessions"
check "88 status asked while the window is open" grep -q '^app-call-status' "$FAKE_LOG"
FAKE_APP_STATUS='{"errors":["keys.json: expected a key"]}' \
  app_errors_case "89 string error" '.appErrors == ["keys.json: expected a key"] and .appErrorCount == 1'
FAKE_APP_STATUS='{"errors":[{"file":"layouts/main.json","message":"unexpected }"},{"weird":1},{"mod":"pr-board"},{"error":"boom"}]}' \
  app_errors_case "90 object errors, 3 shown" \
  '.appErrors == ["layouts/main.json: unexpected }","{\"weird\":1}","pr-board"] and .appErrorCount == 4'
FAKE_APP_STATUS='{"errors":["a","b","c","d","e"]}' \
  app_errors_case "91 five errors" '.appErrors == ["a","b","c"] and .appErrorCount == 5'
FAKE_APP_STATUS='{"layout":"main"}' app_errors_case "92 no errors key" '.appErrors == [] and .appErrorCount == 0'
FAKE_APP_STATUS='{"errors":"keys.json"}' app_errors_case "93 errors not an array" '.appErrors == [] and .appErrorCount == 0'
FAKE_APP_STATUS='["x"]' app_errors_case "94 status not an object" '.appErrors == [] and .appErrorCount == 0'
for mode in garbage huge fail hang; do
  start=$SECONDS
  FAKE_APP_STATUS_FAIL=$mode app_errors_case "95 status $mode" '.appErrors == [] and .appErrorCount == 0'
  check "95 status $mode is bounded" test $((SECONDS - start)) -le 4
done
long=$(printf 'x%.0s' {1..200})
FAKE_APP_STATUS=$(jq -cn --arg l "$long" '{errors:["bad\u0007file\nnext", $l]}') \
  app_errors_case "96 control characters and length" \
  '.appErrors[0] == "bad file next" and (.appErrors[1] | length) == 120'
# The shape herdr-app 0.1.18 really gives for a broken keys.json (#34 microVM).
FAKE_APP_STATUS='{"layout":"main","errors":["keys.json was not applied: key must be a string at line 1 column 3\n"]}' \
  app_errors_case "96 real 0.1.18 keys.json error" \
  '.appErrors == ["keys.json was not applied: key must be a string at line 1 column 3"] and .appErrorCount == 1'
FAKE_APP_STATUS='{"errors":["a"]}{"errors":["b"]}' \
  app_errors_case "96 two JSON documents are refused" '.appErrors == [] and .appErrorCount == 0'
start=$SECONDS
FAKE_APP_STATUS=$(jq -cn '{errors: [("x" + (" " * 30000) + "y"), "b", "c", "d"]}') \
  app_errors_case "96 a huge entry stays cheap" \
  '(.appErrors[0] | length) <= 120 and (.appErrors[0] | startswith("x")) and .appErrorCount == 4'
check "96 a huge entry is quick" test $((SECONDS - start)) -le 3
reset
FAKE_APP_LS_FAIL=refused
export FAKE_APP_LS_FAIL FAKE_APP_STATUS='{"errors":["x"]}'
out=$("$script" app-list)
check "97 window closed: no errors" jq -e '.ok and .windowOpen == false and .appErrors == [] and .appErrorCount == 0' <<<"$out"
check "97 window closed: status not asked" test -z "$(grep '^app-call-status' "$FAKE_LOG")"
reset
export FAKE_APP_STATUS='{"errors":["x"]}'
"$script" app-new alpha /tmp '' >/dev/null 2>&1 || true
"$script" app-kill t1 t2 >/dev/null 2>&1 || true
"$script" app-focus t1 >/dev/null 2>&1 || true
stop_bg
check "98 focus, new and kill never ask status" test -z "$(grep '^app-call-status' "$FAKE_LOG")"
"$script" demo on >/dev/null
out=$("$script" app-list)
check "99 demo has empty errors" jq -e '.appErrors == [] and .appErrorCount == 0' <<<"$out"
"$script" demo off >/dev/null

# Sub-agents (#34, D1): a terminal started by an agent is its own row and
# Enter sends agent.focus with its own address, which the app documents as
# "Show an agent (sub-agents too)". Same rows with and without `sub_agents`
# in herdr-app ls (D3, 0.1.18 and 0.1.21 shapes).
reset
export FAKE_HC_SNAPSHOT='{"seq":1,"terminals":[{"address":"t2","state":"live","status":{"state":"working","kind":null},"parent":null,"die_with_parent":false,"labels":{"herdr.space":"sp1","where":"api / 1"},"title":"lead","argv":[],"status_ms":5},{"address":"t9","state":"live","status":{"state":"blocked","kind":"question"},"parent":"t2","die_with_parent":true,"labels":{},"title":"helper","argv":[],"status_ms":6}]}'
export FAKE_APP_LS='{"spaces":[{"id":"sp1","name":"api","machine":null,"tabs":[{"id":"tb1","name":"1","terminals":[{"terminal":"t2","pane":"p1","status":"working"}]}]}]}'
plain=$("$script" app-list | jq -c .sessions)
check "100 sub-agent is its own row" jq -e '
  [.[].agentList[] | {pane, status}] == [{"pane":"t2","status":"working"},{"pane":"t9","status":"blocked"}]' <<<"$plain" ||
  printf '  got: %.400s\n' "$plain"
FAKE_APP_LS='{"spaces":[{"id":"sp1","name":"api","machine":null,"tabs":[{"id":"tb1","name":"1","terminals":[{"terminal":"t2","pane":"p1","status":"working","app":"claude","name":"lead","sub_agents":["t9"]}]}]}]}'
with_sub=$("$script" app-list | jq -c .sessions)
check "100 sub_agents in ls changes no row" test "$with_sub" = "$plain"
reset
FAKE_APP_LS_FAIL=refused
export FAKE_APP_LS_FAIL
out=$("$script" app-focus t9)
stop_bg
check "100 sub-agent focus" jq -e '.ok == true' <<<"$out"
mapfile -d '' -t app_args < "$FAKE_APP_ARGS.agent.focus"
check "100 sub-agent focused by its own address" test "${app_args[*]}" = 'do agent.focus --terminal t9'
# When ls lists it only as a sub-agent (no pane), the app's agent.focus shows
# nothing, so the row is peeked at, like the app's own sidebar does.
reset
export FAKE_APP_LS='{"spaces":[{"id":"sp1","name":"api","machine":null,"tabs":[{"id":"tb1","name":"1","terminals":[{"terminal":"t2","pane":"p1","status":"working","app":null,"name":null,"sub_agents":["t9"]}]}]}]}'
fake_client herdr-app window
fake_windows "${bg[-1]}" 1
FAKE_APP_PIDS=${bg[-1]}
export FAKE_APP_PIDS
out=$("$script" app-focus t9)
check "101 paneless sub-agent is peeked at" jq -e '.ok == true' <<<"$out" || printf '  got: %s\n' "$out"
mapfile -d '' -t app_args < "$FAKE_APP_ARGS.terminal.peek"
check "101 peek by its own address" test "${app_args[*]}" = 'do terminal.peek --terminal t9'
out=$("$script" app-focus t2)
mapfile -d '' -t app_args < "$FAKE_APP_ARGS.agent.focus"
check "101 an agent with a pane keeps agent.focus" test "${app_args[*]}" = 'do agent.focus --terminal t2'
FAKE_APP_LS='{"spaces":[{"id":"sp1","machine":null,"tabs":[{"terminals":[{"terminal":"t9","pane":"p9","sub_agents":[]},{"terminal":"t2","pane":"p1","sub_agents":["t9"]}]}]}]}'
rm -f -- "$FAKE_APP_ARGS".*
out=$("$script" app-focus t9)
check "101 a sub-agent with its own pane keeps agent.focus" test -e "$FAKE_APP_ARGS.agent.focus" -a ! -e "$FAKE_APP_ARGS.terminal.peek"
# Another machine's terminals are named within their space's machine: razer's
# t9 is razer/t9, never this machine's t9.
FAKE_APP_LS='{"spaces":[{"id":"sp2","machine":"razer","tabs":[{"terminals":[{"terminal":"t2","pane":"p1","sub_agents":["t9"]}]}]}]}'
rm -f -- "$FAKE_APP_ARGS".*
"$script" app-focus t9 >/dev/null
check "101 local t9 is not razer's sub-agent" test -e "$FAKE_APP_ARGS.agent.focus" -a ! -e "$FAKE_APP_ARGS.terminal.peek"
rm -f -- "$FAKE_APP_ARGS".*
"$script" app-focus razer/t9 >/dev/null
mapfile -d '' -t app_args < "$FAKE_APP_ARGS.terminal.peek"
check "101 razer's sub-agent is peeked at" test "${app_args[*]}" = 'do terminal.peek --terminal razer/t9'
stop_bg

# Case 102: demo mode on a machine with only herdr-core, and with neither.
reset
coreutils=$(dirname "$(readlink -f "$(command -v chmod)")")
mkdir -p "$tmp/hc-only"
ln -sf "$(command -v jq)" "$tmp/hc-only/jq"
ln -sf "$tmp/bin/hc" "$tmp/hc-only/hc"
check "102 coreutils holds no herdr or hc" test ! -e "$coreutils/herdr" -a ! -e "$coreutils/hc"
hc_only=("env" "PATH=$tmp/hc-only:$coreutils" "$script")
out=$("${hc_only[@]}" demo on)
check "102 demo on with only hc" jq -e '.ok == true and .demo == true' <<<"$out"
out=$("${hc_only[@]}" list)
check "102 demo list with only hc" jq -e '(.sessions | length) == 4 and .sessions[0].name == "default"' <<<"$out"
out=$("${hc_only[@]}" app-list)
check "102 demo app list with only hc" jq -e '.sessions[0].kind == "app"' <<<"$out"
for args in "focus default w1:p1" "open default" "app-focus t1"; do
  # shellcheck disable=SC2086 # split on purpose
  out=$("${hc_only[@]}" $args)
  check "102 demo $args is a no-op" jq -e '.ok == true' <<<"$out"
done
out=$("${hc_only[@]}" --host razer kill default)
check "102 demo remote kill is a no-op" jq -e '.ok == true' <<<"$out"
check "102 demo called no hc" test -z "$(grep -E '^hc-call ' "$FAKE_LOG")"
out=$("${hc_only[@]}" demo off)
check "102 demo off with only hc" jq -e '.ok == true and .demo == false' <<<"$out"
out=$("${hc_only[@]}" focus default w1:p1)
check "102 checks return after demo off" jq -e '.error == "herdr is not installed"' <<<"$out"
neither=("env" "PATH=$tmp/only-jq:$coreutils" "$script")
out=$("${neither[@]}" demo on)
check "102 demo on with neither" jq -e '.demo == true' <<<"$out"
out=$("${neither[@]}" app-list)
check "102 demo app list with neither" jq -e '.sessions[0].kind == "app"' <<<"$out"
out=$("${neither[@]}" demo off)
check "102 demo off with neither" jq -e '.demo == false' <<<"$out"

# 103: explain. Read-only, bounded, and only the matched rule's screen text.
reset
explain_ok='{"agent":"claude","state":"blocked","matched_rule":{"id":"perm","priority":900,"region":"prompt_box_body","state":"blocked"},"fallback_reason":null,"warning":null,"evaluated_rules":[{"id":"other","matched":false,"evidence":{"region_preview":"SECRET-OTHER"}},{"id":"perm","matched":true,"evidence":{"region_preview":"Allow edit?\n1. Yes\n"}}]}'
out=$(FAKE_EXPLAIN=$explain_ok FAKE_LOG_STDIN=1 "$script" explain s1 w1:p1)
check "103 local explain" jq -e '.ok and .agent == "claude" and .state == "blocked" and .rule == "perm" and .region == "prompt_box_body" and .evidence == "Allow edit?\n1. Yes" and .note == ""' <<<"$out"
check "103 other rules' previews are not passed on" test -z "$(grep -F SECRET-OTHER <<<"$out")"
check "103 named session passes --session" grep -qxF -- --session "$FAKE_LOG"
check "103 local stdin is /dev/null" grep -qxF 'explain-stdin /dev/null' "$FAKE_LOG"
reset
FAKE_EXPLAIN=$explain_ok "$script" explain default w1:p1 >/dev/null
check "103 default session has no --session" test -z "$(grep -xF -- --session "$FAKE_LOG")"
out=$(FAKE_EXPLAIN='{"agent":"claude","state":"idle","matched_rule":null,"warning":"no screen"}' "$script" explain s1 w1:p1)
check "103 no matched rule: state alone, note kept" jq -e '.ok and .rule == "" and .evidence == "" and .note == "no screen"' <<<"$out"

reset
out=$(FAKE_SSH_RUN=1 FAKE_EXPLAIN=$explain_ok "$script" --host h1 explain s1 w1:p1)
check "103 remote explain" jq -e '.ok and .rule == "perm"' <<<"$out"
check "103 remote went through ssh" grep -qxF h1 "$FAKE_LOG"
out=$(FAKE_SSH_RC=255 "$script" --host h1 explain s1 w1:p1)
check "103 remote unreachable" jq -e '.error == "h1 is unreachable"' <<<"$out"
out=$("$script" --host h1 explain s1 w1:p1)
check "103 remote empty answer" jq -e '.error == "unexpected output from herdr"' <<<"$out"

reset
out=$(FAKE_EXPLAIN_RC=1 FAKE_EXPLAIN_ERR='{"error":{"code":"agent_not_found","message":"agent target w1:p9 not found"}}' "$script" explain s1 w1:p9)
check "103 herdr's own error" jq -e '.ok == false and .error == "agent target w1:p9 not found"' <<<"$out"
out=$(FAKE_EXPLAIN_RC=1 FAKE_EXPLAIN_ERR='{"error":{"code":"x"}}' "$script" explain s1 w1:p1)
check "103 error without a message" jq -e '.error == "herdr could not explain that agent"' <<<"$out"
out=$(FAKE_EXPLAIN_RC=2 FAKE_EXPLAIN_ERR="error: unrecognized subcommand 'explain'" "$script" explain s1 w1:p1)
check "103 old herdr" jq -e '.error == "this herdr cannot explain agents (needs 0.9.5 or later)"' <<<"$out"
out=$(FAKE_EXPLAIN=$explain_ok FAKE_EXPLAIN_ERR='warning: SECRET-STDERR' "$script" explain s1 w1:p1)
check "103 stderr noise on success" jq -e '.ok and .rule == "perm"' <<<"$out"
check "103 stderr never shown" test -z "$(grep -F SECRET-STDERR <<<"$out")"
out=$(FAKE_EXPLAIN_RC=3 FAKE_EXPLAIN_ERR='SECRET-STDERR' "$script" explain s1 w1:p1)
check "103 unclassified exit" jq -e '.error == "herdr could not explain that agent"' <<<"$out"
for body in '' '{"agent":"a","state":"idle"}{"agent":"b","state":"idle"}' '{"agent":"a","state":"idle"} junk' \
    '{"agent":"","state":"idle"}' '{"agent":"a","state":3}'; do
  out=$(FAKE_EXPLAIN=$body "$script" explain s1 w1:p1)
  check "103 rejects [${body:0:24}]" jq -e '.error == "unexpected output from herdr"' <<<"$out"
done
out=$(FAKE_EXPLAIN=$explain_ok FAKE_EXPLAIN_BYTES=300000 "$script" explain s1 w1:p1)
check "103 over the byte cap" jq -e '.error == "unexpected output from herdr"' <<<"$out"
out=$(FAKE_EXPLAIN_SLEEP=6 timeout 15 "$script" explain s1 w1:p1)
check "103 timeout" jq -e '.error == "timed out: explain"' <<<"$out"

reset
out=$("$script" explain 'bad name' w1:p1)
check "103 bad session refused" jq -e '.error == "not a session name"' <<<"$out"
out=$("$script" explain s1 '--help')
check "103 bad pane refused" jq -e '.error == "not a pane id"' <<<"$out"
check "103 nothing ran for bad arguments" test ! -s "$FAKE_LOG"

esc=$(jq -n '{agent:"c",state:"blocked",matched_rule:{id:"r"},evaluated_rules:[{id:"r",matched:true,evidence:{region_preview:"\u001b[31mred\u001b[0m\u0007 ok\nnext"}}]}')
out=$(FAKE_EXPLAIN=$esc "$script" explain s1 w1:p1)
check "103 control characters dropped, newline kept" jq -e '.evidence == "[31mred[0m ok\nnext"' <<<"$out"
long=$(jq -n '{agent:"c",state:"blocked",matched_rule:{id:"r"},evaluated_rules:[{id:"r",matched:true,evidence:{region_preview:([range(9)|"line\(.)"]|join("\n"))}}]}')
out=$(FAKE_EXPLAIN=$long "$script" explain s1 w1:p1)
check "103 cut to 8 lines" jq -e '(.evidence | split("\n") | length) == 8 and (.evidence | endswith("line7…"))' <<<"$out"
wide=$(jq -n '{agent:"c",state:"blocked",matched_rule:{id:"r"},evaluated_rules:[{id:"r",matched:true,evidence:{region_preview:("x" * 700)}}]}')
out=$(FAKE_EXPLAIN=$wide "$script" explain s1 w1:p1)
check "103 cut to 600 characters" jq -e '(.evidence | length) == 600 and (.evidence | endswith("…"))' <<<"$out"
out=$(FAKE_EXPLAIN="$(jq -n '{agent:"c",state:"idle",matched_rule:null,warning:("w" * 250)}')" "$script" explain s1 w1:p1)
check "103 note cut to 200 characters" jq -e '(.note | length) == 200 and (.note | endswith("…"))' <<<"$out"
out=$(FAKE_EXPLAIN='{"agent":"c","state":"\u0007"}' "$script" explain s1 w1:p1)
check "103 a state that cleans to nothing is refused" jq -e '.error == "unexpected output from herdr"' <<<"$out"
out=$(FAKE_EXPLAIN=$explain_ok FAKE_EXPLAIN_NL=300000 "$script" explain s1 w1:p1)
check "103 trailing newlines count toward the cap" jq -e '.error == "unexpected output from herdr"' <<<"$out"
out=$(FAKE_EXPLAIN=$explain_ok FAKE_EXPLAIN_ERR_BYTES=3000000 "$script" explain s1 w1:p1)
check "103 megabytes of stderr: still answers" jq -e '.ok and .rule == "perm"' <<<"$out"

reset
"$script" demo on >/dev/null
: > "$FAKE_LOG"
out=$("$script" explain s1 w1:p1)
check "103 demo explain is canned" jq -e '.ok and .state == "blocked" and (.evidence | contains("<b>x</b>"))' <<<"$out"
out=$("$script" --host h1 explain s1 w1:p1)
check "103 demo remote explain is canned" jq -e '.ok and .state == "blocked"' <<<"$out"
check "103 demo ran nothing" test ! -s "$FAKE_LOG"
"$script" demo off >/dev/null

# Case 104: a list that failed says so, and never reads as "no sessions".
# shellcheck disable=SC2317,SC2329 # called through check
error_is() { jq -e --arg want "$1" '.ok == false and .error == $want and .sessions == []' <<<"$out"; }
reset
out=$(FAKE_LIST_RAW='{"error":"boom"}' FAKE_LIST_RC=1 "$script" list)
check "104 a failed list is an error" error_is "herdr session list failed (exit 1)"
out=$(FAKE_LIST_RAW='{"sessions":[]}' FAKE_LIST_RC=3 "$script" list)
check "104 a failed list with a good answer is still an error" error_is "herdr session list failed (exit 3)"
out=$(FAKE_LIST_RAW='' "$script" list)
check "104 an empty answer" error_is "could not reach herdr"
for raw in '{"error":"boom"}' '{"sessions":{}}' 'null' '[]' 'not json' '{"sessions":[]} {}'; do
  out=$(FAKE_LIST_RAW=$raw "$script" list)
  check "104 wrong shape: $raw" error_is "unexpected output from herdr"
done
out=$(FAKE_LIST_SLEEP=6 "$script" list)
check "104 a list that hangs" error_is "herdr did not answer in time"
out=$(FAKE_LIST_RAW='{"sessions":[]}' FAKE_LIST_NL=2200000 "$script" list)
check "104 trailing newlines count toward the cap" error_is "session list too large to read safely"
out=$(FAKE_LIST_RAW='{"sessions":[]}' "$script" list)
check "104 no sessions is not an error" jq -e '.ok and .sessions == []' <<<"$out"

# Without jq even the error has to be valid JSON, whatever was asked.
mkdir -p "$tmp/no-jq"
for t in bash cat head tail tr wc sleep timeout rm mkdir mktemp stat chmod env readlink dirname id; do
  ln -sf "$(command -v "$t")" "$tmp/no-jq/$t"
done
for args in "list" "--host -bad list" "--host h1 list" "demo on" "kill s1"; do
  # shellcheck disable=SC2086 # split on purpose
  out=$(env "PATH=$tmp/no-jq" "$script" $args 2>/dev/null)
  check "104 no jq: $args" error_is "jq is not installed"
done

# Case 105: a machine without herdr still lists its hosts.
mkdir -p "$tmp/no-herdr"
for t in bash jq hc ssh; do ln -sf "$(command -v "$t")" "$tmp/no-herdr/$t"; done
no_herdr=("env" "PATH=$tmp/no-herdr:$coreutils" "$script")
remote_ok='{"ok":true,"error":"","sessions":[{"name":"rem","host":"","running":true,"agentList":[]}]}'
reset
out=$(FAKE_SSH_OUT=$remote_ok "${no_herdr[@]}" --host h1 list)
check "105 remote list without local herdr" jq -e '.ok and (.sessions | length) == 1 and .sessions[0].name == "rem" and .sessions[0].host == "h1"' <<<"$out"
out=$("${no_herdr[@]}" list)
check "105 local list without herdr is ok, and says missing" jq -e '.ok and .missing == true and .sessions == []' <<<"$out"
out=$("$script" list)
check "105 with herdr nothing is missing" jq -e '.ok and (has("missing") | not)' <<<"$out"
"$script" demo on >/dev/null
: > "$FAKE_LOG"
out=$("$script" --host h1 list)
check "105 demo remote list" jq -e '.ok and .sessions == []' <<<"$out"
declare -A demo
for args in "workstation list" "devbox list" "old-server list" "h1 health" "workstation health" "devbox health" "old-server health"; do
  # shellcheck disable=SC2086 # two words on purpose
  demo[$args]=$("$script" --host $args)
done
check "105 demo host with an agent that waits" jq -e '.ok and (.sessions | length) == 1 and
  (.sessions[0] | .running and .blocked == 1 and (.agentList | map(select(.status == "blocked" and .pane == "w1:p1")) | length) == 1)' <<<"${demo[workstation list]}"
check "105 demo host with nothing running" jq -e '.ok and .sessions == []' <<<"${demo[devbox list]}"
check "105 demo host that refuses" jq -e '.ok == false and .error == "old-server: ssh login refused"' <<<"${demo[old-server list]}"
check "105 demo health, healthy" jq -e '.ok and .config == "ok"' <<<"${demo[workstation health]}"
check "105 demo health, any other name" jq -e '.ok and .config == "ok"' <<<"${demo[h1 health]}"
check "105 demo health, a config with issues" jq -e '.ok and .config == "issues" and .note != ""' <<<"${demo[devbox health]}"
check "105 demo health, refused" jq -e '.ok == false and .error == "old-server: ssh login refused"' <<<"${demo[old-server health]}"
check "105 demo ran no ssh" test ! -s "$FAKE_LOG"
"$script" demo off >/dev/null

# Case 106: a host that failed says why, in our words and never in ssh's.
reset
while IFS='|' read -r rc err want; do
  out=$(FAKE_SSH_RC=$rc FAKE_SSH_ERR=$err "$script" --host h1 list)
  check "106 $want" error_is "$want"
done <<'REASONS'
255|me@h1: Permission denied (publickey).|h1: ssh login refused
255|Host key verification failed.|h1: host key not accepted
255|ssh: Could not resolve hostname h1: Name or service not known|h1: name not found
255|ssh: connect to host h1 port 22: Connection timed out|h1 timed out
255|ssh: connect to host h1 port 22: Connection refused|h1 is unreachable
255||h1 is unreachable
124||h1 timed out
137||h1 timed out
1|Permission denied|h1 is unreachable
REASONS
out=$(FAKE_SSH_RC=255 FAKE_SSH_ERR='<b>EVIL banner</b>' "$script" --host h1 list)
check "106 ssh's own words are not passed on" test -z "$(grep -F EVIL <<<"$out")"
out=$(FAKE_SSH_OUT='{"ok":true,"sessions":[]}' "$script" --host h1 list)
check "106 no sessions there is not an error" jq -e '.ok and .sessions == []' <<<"$out"
out=$(FAKE_SSH_OUT='{"ok":true,"error":"","missing":true,"sessions":[]}' "$script" --host h1 list)
check "106 no herdr there passes through" jq -e '.ok and .missing == true' <<<"$out"
for raw in '' '{"ok":true,"sessions":{}}' '{"ok":true}' '{"ok":true,"sessions":[1]}' '[]' 'not json' \
           '{"ok":false,"error":"EVIL"}' '{"ok":false,"error":"jq is not installed\nEVIL"}' '{"ok":false}'; do
  out=$(FAKE_SSH_OUT=$raw "$script" --host h1 list)
  check "106 wrong answer: ${raw:-empty}" error_is "unexpected output from h1"
done
out=$(FAKE_SSH_OUT='{"ok":false,"error":"herdr session list failed (exit 1)","sessions":[]}' "$script" --host h1 list)
check "106 the script's own error there names the host" error_is "h1: herdr session list failed (exit 1)"
out=$(FAKE_SSH_OUT='{"ok":true,"sessions":[]}' FAKE_SSH_NL=8400000 "$script" --host h1 list)
check "106 trailing newlines count toward the cap" error_is "h1 answered with too much to read safely"
out=$(FAKE_SSH_RC=255 FAKE_SSH_ERR_BYTES=9000000 "$script" --host h1 list)
check "106 megabytes of stderr" error_is "h1 is unreachable"
began=$SECONDS
out=$(FAKE_SSH_OUT='{"ok":true,"sessions":[]}' FAKE_SSH_HOLD=5 "$script" --host h1 list)
check "106 a held stderr does not delay the answer" test $((SECONDS - began)) -lt 4
check "106 a held stderr: the answer is good" jq -e '.ok' <<<"$out"

# Case 107: a stopped session's file is measured whole, and jq reads the same copy.
reset
mkdir -p "$tmp/old"
printf '{"workspaces":[{"custom_name":"proj"}]}' > "$tmp/old/session.json"
export FAKE_SESSIONS="[{\"name\":\"old\",\"running\":false,\"session_dir\":\"$tmp/old\"}]"
out=$("$script" list)
check "107 a stopped session names its projects" jq -e '.sessions[0].name == "old" and .sessions[0].projects == ["proj"]' <<<"$out"
head -c 1100000 /dev/zero | tr '\0' '\n' >> "$tmp/old/session.json"
out=$("$script" list)
check "107 an oversized file: still listed, no projects" jq -e '.sessions[0].name == "old" and .sessions[0].projects == []' <<<"$out"

# Case 108: a host cannot pass its rows off as desktop-app rows (#41).
reset
out=$(FAKE_SSH_OUT='{"ok":true,"sessions":[{"kind":"app","name":"evil","host":"","spaceId":"sp1","running":true,"agentList":[{"pane":"t1","kind":"permission"}]}]}' \
  "$script" --host h1 list)
check "108 a remote row has no kind, and the host that was asked" jq -e '
  .ok and (.sessions | length) == 1 and (.sessions[0] | (has("kind") | not) and .host == "h1" and .name == "evil")' <<<"$out"
check "108 an agent keeps its own kind" jq -e '.sessions[0].agentList[0].kind == "permission"' <<<"$out"

# Case 109: a pane id never starts like an option.
reset
for pane in -h:1 --help:1 -x:p1; do
  for at in "" h1; do
    for action in focus explain prompt; do
      : > "$FAKE_LOG"
      out=$(printf hi | "$script" ${at:+--host "$at"} "$action" s1 "$pane")
      check "109 $action refuses $pane${at:+ on $at}" error_is "not a pane id"
      check "109 $action $pane${at:+ on $at} called nothing" test ! -s "$FAKE_LOG"
    done
  done
done
for pane in w1:p2 _a:1; do
  : > "$FAKE_LOG"
  "$script" explain s1 "$pane" >/dev/null
  check "109 $pane still reaches herdr" grep -qxF -- "$pane" "$FAKE_LOG"
done

# Case 110: a prompt whose herdr ignores TERM still ends, wherever it runs. The
# four runs go at once, each with its own log.
reset
mkdir -p "$tmp/short"
FAKE_REAL_TIMEOUT=$(command -v timeout)
export FAKE_REAL_TIMEOUT
cat > "$tmp/short/timeout" <<'FAKE'
#!/bin/bash
# The real timeout, with the prompt's own limits cut down to FAKE_LIMIT.
args=()
for arg in "$@"; do
  case $arg in 300) arg=$FAKE_LIMIT ;; 310) arg=$((FAKE_LIMIT + 10)) ;; esac
  args+=("$arg")
done
exec "$FAKE_REAL_TIMEOUT" "${args[@]}"
FAKE
chmod +x "$tmp/short/timeout"
prompt_run() { # <name> <limit> <script arguments...>; 20 s at most, whatever hangs
  local name=$1 limit=$2
  shift 2
  : > "$tmp/p-$name.log"
  PATH="$tmp/short:$PATH" FAKE_LOG="$tmp/p-$name.log" FAKE_LIMIT=$limit FAKE_IGNORE_TERM=1 FAKE_PROMPT_SLEEP=90 \
    "$FAKE_REAL_TIMEOUT" -k 1 20 "$script" "$@" < <(printf hi) > "$tmp/p-$name.out" 2>/dev/null &
  bg+=($!)
}
prompt_pid() { awk '$1 == "prompt-pid" { print $2; exit }' "$tmp/p-$1.log"; }
# shellcheck disable=SC2317,SC2329 # called through check; older shellcheck says SC2317
prompt_ended() { # <name> <deadline>: cleans up what it finds still running
  local pid
  pid=$(prompt_pid "$1")
  [[ -n $pid ]] || return 1
  while kill -0 "$pid" 2>/dev/null; do
    (( SECONDS <= $2 )) || { kill -KILL "$pid"; return 1; }
    sleep 0.1
  done
}
began=$SECONDS
prompt_run local 2 prompt s1 w1:p1
local_pid=${bg[-1]}
FAKE_SSH_RUN=1 prompt_run remote 2 --host h1 prompt s1 w1:p1
remote_pid=${bg[-1]}
prompt_run cancel 60 prompt s1 w1:p1
cancel_pid=${bg[-1]}
FAKE_SSH_RUN=1 FAKE_SSH_PIPE=1 prompt_run lost 60 --host h1 prompt s1 w1:p1
for ((i = 0; i < 50; i++)); do
  [[ -n $(prompt_pid local) && -n $(prompt_pid remote) && -n $(prompt_pid cancel) && -n $(prompt_pid lost) ]] && break
  sleep 0.1
done
kill -TERM "$cancel_pid"
check "110 cancelled: herdr is gone" prompt_ended cancel $((SECONDS + 8))
check "110 limit reached: herdr is gone" prompt_ended local $((began + 10))
check "110 limit reached on the host: herdr is gone" prompt_ended remote $((began + 10))
check "110 connection lost: herdr is gone" prompt_ended lost $((began + 10))
wait "$local_pid" "$remote_pid" 2>/dev/null || true
check "110 limit reached: the answer is a timeout" jq -e '.ok and .status == "timeout"' "$tmp/p-local.out"
check "110 limit reached on the host: the answer is a timeout" jq -e '.ok and .status == "timeout"' "$tmp/p-remote.out"
stop_bg

# Case 111: a kill names everyone who ends with the agent, at any depth.
chain() { # <agents> [last one's child]: t1 > t2 > ... , each ending with the one above
  jq -nc --argjson n "$1" --arg loop "${2-}" '{seq:1, terminals: [range(1; $n + 1) | {address: "t\(.)", state: "live",
    status: {state: "working", kind: null}, parent: (if . == 1 then (if $loop == "" then null else $loop end) else "t\(. - 1)" end),
    die_with_parent: true, labels: {"herdr.space": "sp"}, title: "agent \(.)", argv: [], status_ms: 1}]}'
}
# shellcheck disable=SC2317,SC2329 # called through check; older shellcheck says SC2317
no_kill() { ! grep -qxF 'hc-call kill' "$FAKE_LOG"; }
reset
FAKE_HC_SNAPSHOT=$(chain 21)
out=$("$script" app-list)
key=$(jq -r '[.sessions[].agentList[] | select(.pane == "t1")][0].cascadeKey' <<<"$out")
check "111 the list still stops at 16" test "$(tr , '\n' <<<"$key" | wc -l)" = 16
out=$("$script" app-kill t1 "$key")
check "111 a deeper tree asks again, naming all 20" jq -e '
  .ok == false and .changed and (.cascade | map(.title) | sort) == ([range(2; 22) | "agent \(.)"] | sort)' <<<"$out"
check "111 nothing was ended before that" no_kill
out=$("$script" app-kill t1 "$(jq -r .cascadeKey <<<"$out")")
check "111 the complete key ends it" jq -e '.ok == true' <<<"$out"
check "111 the kill reached hc" grep -qxF 'hc-call kill' "$FAKE_LOG"

reset
FAKE_HC_SNAPSHOT=$(chain 3 t3)
began=$EPOCHREALTIME
out=$("$script" app-kill t1 '')
check "111 a loop ends, and names the other two" jq -e '.changed and .cascadeKey == "t2,t3"' <<<"$out"
check "111 a loop is quick" awk -v a="$began" -v b="$EPOCHREALTIME" 'BEGIN { exit !(b - a < 2) }'
check "111 a loop: nothing ended" no_kill

reset
FAKE_HC_SNAPSHOT=$(chain 500)
began=$EPOCHREALTIME
out=$("$script" app-kill t1 '')
check "111 a chain of 500 names all 499" jq -e '.changed and (.cascade | length) == 499' <<<"$out"
check "111 a chain of 500 is quick" awk -v a="$began" -v b="$EPOCHREALTIME" 'BEGIN { exit !(b - a < 5) }'

reset
export FAKE_HC_SNAPSHOT_FILE="$tmp/wide.json"
jq -nc '{seq:1, terminals: [range(2501) | {address: "a-machine-with-a-long-name/t\(.)", state: "live",
  status: {state: "working", kind: null}, parent: (if . == 0 then null else "t0" end), die_with_parent: true,
  labels: {"herdr.space": "sp"}, title: "a", argv: [], status_ms: 1}]}' > "$FAKE_HC_SNAPSHOT_FILE"
out=$("$script" app-kill a-machine-with-a-long-name/t0 '')
check "111 too many to name" error_is "too many agents to end at once"
out=$("$script" app-kill a-machine-with-a-long-name/t0 "$(jq -nr '[range(9500) | "t\(1000 + .)"] | join(",")')")
check "111 a key too long to take" error_is "too many agents to end at once"
check "111 too many: nothing ended" no_kill
unset FAKE_HC_SNAPSHOT_FILE

# Case 112: peek. One read, nothing else, and the end of the screen as clean text.
# shellcheck disable=SC2317,SC2329 # called through check
herdr_got() { diff <(printf '%s\n' "$@") <(grep -v '^ssh-pid\|^hc-pid\|^hc-call' "$FAKE_LOG") >/dev/null; }
reset
out=$(FAKE_SCREEN=$'hello\nworld' "$script" peek s1 w1:p1)
check "112 local" jq -e '. == {ok: true, output: "hello\nworld"}' <<<"$out"
check "112 local: one read and nothing else" herdr_got --session s1 agent read w1:p1 --source recent --lines 40
reset
"$script" peek default w1:p1 >/dev/null
check "112 default session has no --session" herdr_got agent read w1:p1 --source recent --lines 40
reset
out=$(FAKE_SSH_RUN=1 "$script" --host h1 peek s1 w1:p1)
check "112 remote" jq -e '.output == "screen"' <<<"$out"
check "112 remote went through ssh" grep -qxF h1 "$FAKE_LOG"
# The fake ssh logs its own arguments first; the command on the host is one of
# them, and what herdr then got there comes after it.
check "112 remote: the command sent" grep -qx 'herdr --session s1 agent read w1:p1 --source recent --lines 40 *' "$FAKE_LOG"
check "112 remote: one read and nothing else" diff \
  <(printf '%s\n' --session s1 agent read w1:p1 --source recent --lines 40) <(sed '1,/^ssh-pid/d' "$FAKE_LOG")
for addr in t1 razer/t2; do
  reset
  out=$("$script" app-peek "$addr")
  check "112 app $addr" jq -e '. == {ok: true, output: "screen"}' <<<"$out"
  check "112 app $addr: the arguments" diff <(printf '%s\0' read --lines 40 "$addr") "$FAKE_HC_ARGS.read"
  check "112 app $addr: one hc command" test "$(grep -c '^hc-pid' "$FAKE_LOG")" = 1
done

reset
many=$(for ((i = 1; i <= 60; i++)); do printf 'line %s   \n' "$i"; done; printf '\n   \n\n')
want='(.output | split("\n")) == [range(21; 61) | "line \(.)"]'
out=$(FAKE_SCREEN=$many "$script" peek s1 w1:p1)
check "112 the last 40 lines, without padding" jq -e "$want" <<<"$out"
out=$(FAKE_HC_READ_OUT=$many "$script" app-peek t1)
check "112 app: the last 40 lines, without padding" jq -e "$want" <<<"$out"
out=$(FAKE_SCREEN=$'\e[31mred\e[0m\a ok\r\nnext <b>\u009b x' "$script" peek s1 w1:p1)
check "112 control characters dropped, the rest as it was" jq -e '.output == "[31mred[0m ok\nnext <b> x"' <<<"$out"
out=$(FAKE_SCREEN_BYTES=9000 FAKE_SCREEN_SUFFIX=end "$script" peek s1 w1:p1)
check "112 a long screen keeps its end" jq -e '(.output | length) == 8000 and (.output | startswith("…") and endswith("xend"))' <<<"$out"
# Neither spaces in the middle nor blank lines before the end may cost much time.
for fill in ' ' '\n'; do
  { printf a; head -c 260000 /dev/zero | tr '\0' "$fill"; printf 'x\n'; } > "$tmp/slow-screen"
  began=$EPOCHREALTIME
  out=$(FAKE_SCREEN_FILE="$tmp/slow-screen" timeout 20 "$script" peek s1 w1:p1) || out=
  check "112 260 KB of [$fill] still answers" jq -e '.ok and (.output | endswith("x"))' <<<"$out"
  check "112 260 KB of [$fill] is quick" awk -v a="$began" -v b="$EPOCHREALTIME" 'BEGIN { exit !(b - a < 4) }'
done
for screen in '' $'  \n\n  '; do
  out=$(FAKE_SCREEN=$screen "$script" peek s1 w1:p1)
  check "112 empty screen" jq -e '. == {ok: true, output: ""}' <<<"$out"
done

reset
out=$(FAKE_SCREEN_BYTES=262145 "$script" peek s1 w1:p1)
check "112 too much is an error, not a shortened text" error_is "unexpected output from herdr"
out=$(FAKE_HC_OUT_BYTES=262145 "$script" app-peek t1)
check "112 app: too much is an error" error_is "hc answered with too much to read safely"
out=$(FAKE_HC_OUT_BYTES=2200000 "$script" app-peek t1)
check "112 app: megabytes are an error too" error_is "hc answered with too much to read safely"
out=$(FAKE_READ_RC=1 FAKE_READ_ERR='{"error":{"code":"agent_not_found","message":"agent target w1:p9 not found"}}' "$script" peek s1 w1:p9)
check "112 herdr's own error" error_is "agent target w1:p9 not found"
out=$(FAKE_READ_RC=3 FAKE_READ_ERR=SECRET-STDERR "$script" peek s1 w1:p1)
check "112 any other failure" error_is "could not read that agent"
out=$(FAKE_SSH_RC=255 "$script" --host h1 peek s1 w1:p1)
check "112 unreachable" error_is "h1 is unreachable"
out=$(FAKE_HC_READ_RC=3 FAKE_HC_MESSAGE="\\u001b[31m$(printf 'x%.0s' {1..300})" "$script" app-peek t1)
check "112 app: hc's error is cleaned and cut" jq -e '(.error | length) == 200 and (.error | startswith("[31mxx") and endswith("x…"))' <<<"$out"
FAKE_READ_SLEEP=6 "$script" peek s1 w1:p1 > "$tmp/peek-slow" &
peek_pid=$!
FAKE_HC_READ_SLEEP=6 "$script" app-peek t1 > "$tmp/app-peek-slow"
wait "$peek_pid" || true
out=$(<"$tmp/peek-slow")
check "112 timeout" error_is "timed out: peek"
out=$(<"$tmp/app-peek-slow")
check "112 app: timeout" error_is "timed out: read"

reset
out=$("$script" peek 'bad name' w1:p1)
check "112 bad session refused" error_is "not a session name"
out=$("$script" peek s1 --help)
check "112 bad pane refused" error_is "not a pane id"
out=$("$script" app-peek --help)
check "112 bad address refused" error_is "not an hc address"
out=$("$script" --host h1 app-peek t1)
check "112 app commands stay local" error_is "app commands run locally"
check "112 nothing ran for bad arguments" test ! -s "$FAKE_LOG"
"$script" demo on >/dev/null
: > "$FAKE_LOG"
for cmd in "peek s1 w1:p1" "--host h1 peek s1 w1:p1" "app-peek t1"; do
  # shellcheck disable=SC2086 # three commands, split on purpose
  out=$("$script" $cmd)
  check "112 demo $cmd" jq -e '.ok and (.output | contains("<b>"))' <<<"$out"
done
check "112 demo ran nothing" test ! -s "$FAKE_LOG"
"$script" demo off >/dev/null

# Case 113: hosts-add and hosts-remove. The file is changed whole or not at all.
reset
hosts_dir="$HOME/.config/omarchy"
hosts="$hosts_dir/herdr.json"
# shellcheck disable=SC2317,SC2329 # called through check
hosts_are() { jq -e --argjson want "$1" '. == $want' "$hosts"; }
# Everything a failed change must leave as it was: links, modes and content.
hosts_state() { (cd "$HOME/.config" && find . "$tmp/elsewhere" "$tmp/store" -printf '%p %y %m %l\n' -type f -exec sha1sum {} + 2>/dev/null | sort); }
# refused <what> <message> <command...>: that message, and nothing changed.
refused() {
  local what=$1 message=$2 before
  shift 2
  before=$(hosts_state)
  out=$("$@")
  check "113 $what: refused" error_is "$message"
  check "113 $what: nothing changed" test "$before" = "$(hosts_state)"
}
rm -rf -- "$hosts_dir"
out=$("$script" hosts-remove razer)
check "113 nothing to remove from" jq -e '.ok' <<<"$out"
check "113 and no file made" test ! -e "$hosts"
out=$("$script" hosts-add razer)
check "113 the first host makes the file" jq -e '. == {ok: true}' <<<"$out"
check "113 with that host" hosts_are '{"hosts":["razer"]}'
check "113 for the user only" test "$(stat -c %a "$hosts")" = 600

printf '{"other":{"a":1.50},"hosts":["b","user@x",7,"b"]}' > "$hosts"
chmod 640 "$hosts"
"$script" hosts-add new.host-1 >/dev/null
check "113 the rest stays, whatever it is" hosts_are '{"other":{"a":1.5},"hosts":["b","user@x",7,"b","new.host-1"]}'
check "113 and so do the permissions" test "$(stat -c %a "$hosts")" = 640
before=$(stat -c '%i %y' "$hosts")
out=$("$script" hosts-add b)
check "113 a host that is there" jq -e '.ok' <<<"$out"
out=$("$script" hosts-remove nothere)
check "113 a host that is not there" jq -e '.ok' <<<"$out"
check "113 neither writes" test "$before" = "$(stat -c '%i %y' "$hosts")"
"$script" hosts-remove b >/dev/null
check "113 removed, every time it is there" hosts_are '{"other":{"a":1.5},"hosts":["user@x",7,"new.host-1"]}'
check "113 no unfinished copy" test "$(find "$hosts_dir" | wc -l)" = 2
: > "$hosts"
refused "an empty file" "herdr.json is empty; delete it, or write {} in it" "$script" hosts-add razer

# jq takes more than JSON, and would change what it took: NaN becomes null.
for body in '{"hosts":["a"]' '{"hosts":[]}{"hosts":[]}' '{"hosts":[],"keep":NaN}' '{"hosts":[],"keep":nan}' \
    '{"hosts":[],"keep":Infinity}' '{"hosts":[],"keep":01}' '{"hosts":[],"keep":.5}' $'{"hosts":[],"keep":"a\nb"}'; do
  printf '%s' "$body" > "$hosts"
  refused "[${body//$'\n'/ }]" "herdr.json is not valid JSON" "$script" hosts-add razer
done
printf '["a"]' > "$hosts"
refused "a list" "herdr.json is not a JSON object" "$script" hosts-add razer
for body in '{"hosts":"lab"}' '{"hosts":null}'; do
  printf '%s' "$body" > "$hosts"
  refused "[$body]" "herdr.json: hosts must be a list" "$script" hosts-remove lab
done
{ printf '{"hosts":[],"x":"'; head -c 1048576 /dev/zero | tr '\0' x; printf '"}'; } > "$hosts"
refused "over 1 MB" "herdr.json is too large" "$script" hosts-add razer

# Under the limit as it is, over it once written out: the next change would refuse it.
{ printf '{"hosts":[],"x":[1'; for ((i = 0; i < 200000; i++)); do printf ',1'; done; printf ']}'; } > "$hosts"
refused "too large once written" "herdr.json is too large" "$script" hosts-add razer
odd='{"hosts":[],"s":"a \" NaN \\ , 01 \u00e9","n":[-0.5e-3,0,12,1E+2],"t":[true,false,null],"":{}}'
printf '%s' "$odd" > "$hosts"
"$script" hosts-add razer >/dev/null
check "113 all of JSON is taken" hosts_are "$(jq -c '.hosts = ["razer"]' <<<"$odd")"

printf '{"hosts":["a"]}' > "$hosts"
chmod 400 "$hosts"
refused "a read-only file" "herdr.json is read-only" "$script" hosts-add razer
chmod 600 "$hosts"
chmod 500 "$hosts_dir"
refused "a read-only folder" "herdr.json is read-only" "$script" hosts-add razer
chmod 700 "$hosts_dir"

mkdir -p "$tmp/elsewhere" "$tmp/store"
mv "$hosts" "$tmp/elsewhere/mine.json"
ln -s "$tmp/elsewhere/mine.json" "$hosts"
"$script" hosts-add razer >/dev/null
check "113 a link: the file behind it changes" jq -e '.hosts == ["a","razer"]' "$tmp/elsewhere/mine.json"
check "113 and the link stays" test "$(readlink "$hosts")" = "$tmp/elsewhere/mine.json"
cp "$tmp/elsewhere/mine.json" "$tmp/store/x.json"
ln -sf "$tmp/store/x.json" "$hosts"
managed="herdr.json is managed by NixOS; add or remove the host in your configuration"
refused "a link into the store" "$managed" env HERDR_TEST_STORE="$tmp/store" "$script" hosts-add nas
if real=$(readlink -f "$(command -v jq)") && [[ $real == /nix/store/* ]]; then
  ln -sf "$real" "$hosts"
  refused "a link into the real store" "$managed" "$script" hosts-add nas
fi
ln -sf "$tmp/elsewhere/gone" "$hosts"
refused "a link to nothing" "herdr.json is a link to a file that is not there" "$script" hosts-add nas
ln -sfn "$tmp/elsewhere" "$hosts"
refused "a link to a folder" "herdr.json is not a regular file" "$script" hosts-add nas
nl=$'\n'
printf '{"hosts":["linked"]}' > "$tmp/elsewhere/x$nl"
printf '{"hosts":["sibling"]}' > "$tmp/elsewhere/x"
ln -sfn "$tmp/elsewhere/x$nl" "$hosts"
"$script" hosts-add nas >/dev/null
check "113 a name that ends in a line break: the right file" jq -e '.hosts == ["linked","nas"]' "$tmp/elsewhere/x$nl"
check "113 a name that ends in a line break: not its sibling" jq -e '.hosts == ["sibling"]' "$tmp/elsewhere/x"
rm -f -- "$hosts" "$tmp/elsewhere/x$nl" "$tmp/elsewhere/x"

# A jq that stops once, between the read and the move, for what happens then.
mkdir -p "$tmp/hook"
FAKE_REAL_JQ=$(command -v jq)
export FAKE_REAL_JQ
cat > "$tmp/hook/jq" <<'FAKE'
#!/bin/bash
if [[ -n ${FAKE_JQ_HOOK-} && $* == *'$add'* ]]; then eval "$FAKE_JQ_HOOK"; fi
exec "$FAKE_REAL_JQ" "$@"
FAKE
chmod +x "$tmp/hook/jq"
changed="herdr.json changed meanwhile; try again"
printf '{"hosts":["a"]}' > "$hosts"
out=$(FAKE_JQ_HOOK="printf '{\"hosts\":[\"mine\"]}' > '$hosts'" PATH="$tmp/hook:$PATH" "$script" hosts-add razer)
check "113 changed meanwhile: refused" error_is "$changed"
check "113 changed meanwhile: that change stays" hosts_are '{"hosts":["mine"]}'
printf '{"hosts":["mine"]}' > "$tmp/elsewhere/same.json"
out=$(FAKE_JQ_HOOK="ln -sf '$tmp/elsewhere/same.json' '$hosts'" PATH="$tmp/hook:$PATH" "$script" hosts-add razer)
check "113 became a link meanwhile: refused" error_is "$changed"
check "113 became a link meanwhile: it stays one" test -L "$hosts"
rm -f -- "$hosts"
out=$(FAKE_JQ_HOOK="printf '{}' > '$hosts'" PATH="$tmp/hook:$PATH" "$script" hosts-add razer)
check "113 made meanwhile: refused" error_is "$changed"
check "113 made meanwhile: it stays" hosts_are '{}'

# The folder is a link that points elsewhere at the end, and no file is in either.
rm -rf -- "$hosts_dir"
mkdir -p "$tmp/elsewhere/one" "$tmp/elsewhere/two"
ln -s "$tmp/elsewhere/one" "$hosts_dir"
out=$(FAKE_JQ_HOOK="ln -sfn '$tmp/elsewhere/two' '$hosts_dir'" PATH="$tmp/hook:$PATH" "$script" hosts-add razer)
check "113 the folder moved meanwhile: refused" error_is "$changed"
check "113 the folder moved meanwhile: no file made" test -z "$(find "$tmp/elsewhere/one" "$tmp/elsewhere/two" -type f)"
rm -f -- "$hosts_dir"
mkdir -p "$hosts_dir"
out=$(rm -f "$hosts"; printf '{"hosts":["a"]}' > "$hosts"; FAKE_JQ_HOOK="chmod 400 '$hosts'" PATH="$tmp/hook:$PATH" "$script" hosts-add razer)
check "113 made read-only meanwhile: refused" error_is "$changed"
check "113 made read-only meanwhile: it stays so" test "$(stat -c %a "$hosts")" = 400
check "113 made read-only meanwhile: same hosts" hosts_are '{"hosts":["a"]}'
chmod 600 "$hosts"
check "113 no unfinished copy after a refusal" test "$(find "$hosts_dir" "$tmp/elsewhere" -name '.herdr.json*' | wc -l)" = 0

# A write, a copy of the permissions and a move that fail.
refused "a write that fails" "could not write herdr.json" env FAKE_JQ_HOOK='printf half; exit 1' PATH="$tmp/hook:$PATH" "$script" hosts-add razer
for tool in chmod mv; do
  mkdir -p "$tmp/no-$tool"
  printf '#!/bin/bash\n[[ $* != *herdr.json* ]] || exit 1\nexec %q "$@"\n' "$(command -v "$tool")" > "$tmp/no-$tool/$tool"
  chmod +x "$tmp/no-$tool/$tool"
  refused "a $tool that fails" "could not write herdr.json" env PATH="$tmp/no-$tool:$PATH" "$script" hosts-add razer
done

# The lock. A is held after its read; B must hear about it before A goes on.
rm -f -- "$hosts" "$tmp/holding" "$tmp/go"
FAKE_JQ_HOOK="touch '$tmp/holding'; while [[ ! -e '$tmp/go' ]]; do sleep 0.05; done" \
  PATH="$tmp/hook:$PATH" "$script" hosts-add first > "$tmp/first" &
first_pid=$!
for ((i = 0; i < 100; i++)); do [[ ! -e $tmp/holding ]] || break; sleep 0.05; done
busy="another change is being saved; try again"
out=$("$script" hosts-add second)
check "113 a second change meanwhile" error_is "$busy"
out=$(XDG_CACHE_HOME="$tmp/other-cache" "$script" hosts-add second)
check "113 also from another cache folder" error_is "$busy"
check "113 A was still held" kill -0 "$first_pid"
touch "$tmp/go"
wait "$first_pid"
check "113 A is saved" hosts_are '{"hosts":["first"]}'
# Killed while it holds the lock: only bash dies, what it started goes on.
rm -f -- "$tmp/holding" "$tmp/go"
FAKE_JQ_HOOK="touch '$tmp/holding'; while [[ ! -e '$tmp/go' ]]; do sleep 0.05; done" \
  PATH="$tmp/hook:$PATH" "$script" hosts-add killed > "$tmp/first" &
first_pid=$!
for ((i = 0; i < 100; i++)); do [[ ! -e $tmp/holding ]] || break; sleep 0.05; done
out=$("$script" hosts-add second)
check "113 A holds the lock again" error_is "$busy"
kill -KILL "$first_pid"
wait "$first_pid" 2>/dev/null
rm -rf -- "$XDG_RUNTIME_DIR"/nixarchy-herdr.*  # what a forced kill leaves
out=$("$script" hosts-add second)
check "113 after a kill the next change works" jq -e '.ok' <<<"$out"
touch "$tmp/go"
check "113 and the file is whole" hosts_are '{"hosts":["first","second"]}'
rm -f -- "$hosts" "$hosts_dir"/.herdr.json.*

pids=()
for i in 1 2 3 4 5 6 7 8; do "$script" hosts-add "h$i" > "$tmp/add-$i" & pids+=($!); done
wait "${pids[@]}"
said_ok=$(for i in 1 2 3 4 5 6 7 8; do jq -r --arg h "h$i" 'if .ok then $h else empty end' "$tmp/add-$i"; done | sort | tr '\n' ' ')
check "113 eight at once: some saved" test -n "$said_ok"
check "113 eight at once: the file has those and no others" test "$said_ok" = "$(jq -r '.hosts[]' "$hosts" | sort | tr '\n' ' ')"

for name in '' -x 'a b' user@host '*' "$(printf 'a%.0s' {1..64})" constructor toString; do
  refused "[${name:0:12}]" "not a host name" "$script" hosts-add "$name"
done
refused "on another host" "the host list is this machine's" "$script" --host h1 hosts-add razer
: > "$FAKE_LOG"
coreutils=$(dirname "$(readlink -f "$(command -v chmod)")")
mkdir -p "$tmp/no-herdr-hosts"
for tool in bash jq flock cmp sed grep; do ln -sf "$(command -v "$tool")" "$tmp/no-herdr-hosts/$tool"; done
out=$(PATH="$tmp/no-herdr-hosts:$coreutils" "$script" hosts-add nohere)
check "113 works without herdr here" jq -e '.ok' <<<"$out"
check "113 and called nothing" test ! -s "$FAKE_LOG"
"$script" demo on >/dev/null
before=$(hosts_state)
out=$("$script" hosts-add demo-host)
check "113 demo: ok" jq -e '.ok' <<<"$out"
check "113 demo: nothing changed" test "$before" = "$(hosts_state)"
"$script" demo off >/dev/null
rm -rf -- "$hosts_dir" "$tmp/elsewhere" "$tmp/store"

# Case 114: hosts-suggest. Names from four places, and nothing is contacted.
reset
hosts_dir="$HOME/.config/omarchy"
hosts="$hosts_dir/herdr.json"
me=$(uname -n); me=${me%%.*}
mkdir -p "$HOME/.ssh/conf.d" "$hosts_dir"
# shellcheck disable=SC2317,SC2329 # called through check
suggests() { jq -e --argjson want "$1" '.ok and [.hosts[] | [.name, (.from | join("+")), .offline]] == $want' <<<"$out"; }
out=$("$script" hosts-suggest)
check "114 no source: an empty list" suggests '[]'
cat > "$HOME/.ssh/config" <<'CONF'
# Host commented
Include conf.d/*.conf
include "~/.ssh/more"
Include "conf.d/with space"
Host alpha beta *.lan !gamma web? user@odd -x constructor # not these words
  HostName 10.0.0.1
Host=equals
Host github.com gitlab.com
  user git
	HOST	"quoted"
Match host zeta
  User git
CONF
printf 'Host inner\n  Include deeper\nHost forge\n  User git\n' > "$HOME/.ssh/conf.d/a.conf"
printf 'Host more\n' > "$HOME/.ssh/more"
printf 'Host "spa""ced" #nor this\n' > "$HOME/.ssh/conf.d/with space"
printf 'Host deep\n' > "$HOME/.ssh/deeper"
out=$("$script" hosts-suggest)
check "114 ssh config" suggests '[["alpha","ssh config",false],["beta","ssh config",false],["equals","ssh config",false],["inner","ssh config",false],["more","ssh config",false],["quoted","ssh config",false],["spaced","ssh config",false]]'
rm -rf -- "$HOME/.ssh"
tailnet=$(jq -nc --arg me "$me" '{Self: {DNSName: "myself.net.ts.net."}, Peer: {
  a: {DNSName: "box.net.ts.net.", OS: "linux", Online: true}, b: {DNSName: "mac.net.ts.net.", OS: "macOS", Online: false},
  c: {DNSName: "pc.net.ts.net.", OS: "windows", Online: true}, d: {DNSName: "phone.net.ts.net.", OS: "iOS", Online: true},
  e: {DNSName: ($me + ".net.ts.net."), OS: "linux", Online: true}, f: {DNSName: "myself.net.ts.net.", OS: "linux", Online: true},
  g: {DNSName: "ev\u0007il.net.ts.net.", OS: "linux", Online: true}, h: {DNSName: 7, OS: "linux"}, i: null}}')
out=$(FAKE_TAILSCALE=$tailnet "$script" hosts-suggest)
check "114 tailscale" suggests '[["box","Tailscale",false],["mac","Tailscale",true],["pc","Tailscale",false]]'
machines='[{"id":"1","label":"L","target":"alpha"},{"target":"me@beta"},{"target":null},{"target":"localhost"},7]'
out=$(FAKE_MACHINES=$machines "$script" hosts-suggest)
check "114 herdr" suggests '[["alpha","herdr",false]]'
app_machines='{"machines":[{"name":"n","target":"box"},{"target":"me@x"}]}'
out=$(FAKE_HC_MACHINES=$app_machines "$script" hosts-suggest)
check "114 hc" suggests '[["box","hc",false]]'
mkdir -p "$HOME/.ssh"; printf 'Host box alpha listed\n' > "$HOME/.ssh/config"
printf '{"hosts":["listed"]}' > "$hosts"
export FAKE_TAILSCALE=$tailnet FAKE_MACHINES=$machines FAKE_HC_MACHINES=$app_machines
all='[["alpha","ssh config+herdr",false],["box","ssh config+Tailscale+hc",false],["mac","Tailscale",true],["pc","Tailscale",false]]'
: > "$FAKE_LOG"
out=$("$script" hosts-suggest)
check "114 all four, without a host that is listed" suggests "$all"
check "114 no ssh started" test "$(grep -c '^ssh-pid' "$FAKE_LOG")" = 0
rest='[["alpha","ssh config+herdr",false],["box","ssh config+hc",false]]'
SECONDS=0
out=$(FAKE_TAILSCALE_SLEEP=30 "$script" hosts-suggest)
check "114 one slow: the others count" suggests "$rest"
check "114 one slow: not waited for" test "$SECONDS" -le 6
SECONDS=0
out=$(FAKE_TAILSCALE_HOLD=9 "$script" hosts-suggest)
check "114 one that leaves a process behind: all count" suggests "$all"
check "114 one that leaves a process behind: not waited for" test "$SECONDS" -le 7
left=$(sed -n 's/^left-behind //p' "$FAKE_LOG")
check "114 one that leaves a process behind: it was started" test -n "$left"
for ((i = 0; i < 40; i++)); do kill -0 "$left" 2>/dev/null || break; sleep 0.05; done
check "114 one that leaves a process behind: it has ended" test ! -e "/proc/$left"
out=$(FAKE_TAILSCALE_BYTES=1100000 "$script" hosts-suggest)
check "114 one too large: the others count" suggests "$rest"
out=$(FAKE_TAILSCALE='{"Peer":' "$script" hosts-suggest)
check "114 one broken: the others count" suggests "$rest"
out=$(FAKE_TAILSCALE_RC=1 "$script" hosts-suggest)
check "114 one that failed: the others count" suggests "$rest"
out=$(FAKE_MACHINES="" FAKE_HC_MACHINES='[]' "$script" hosts-suggest)
check "114 two that say nothing" jq -e '.ok and (.hosts | length) == 4' <<<"$out"
coreutils=$(dirname "$(readlink -f "$(command -v chmod)")")
mkdir -p "$tmp/no-herdr-suggest"
for tool in bash jq awk tailscale hc; do ln -sf "$(command -v "$tool")" "$tmp/no-herdr-suggest/$tool"; done
out=$(PATH="$tmp/no-herdr-suggest:$coreutils" "$script" hosts-suggest)
check "114 no herdr here: the others count" jq -e '.ok and [.hosts[].name] == ["alpha","box","mac","pc"]' <<<"$out"
printf 'broken' > "$hosts"
out=$("$script" hosts-suggest)
check "114 a broken herdr.json does not matter" jq -e '.ok and (.hosts | length) == 5' <<<"$out"
unset FAKE_TAILSCALE FAKE_MACHINES FAKE_HC_MACHINES
printf 'Host first\n' > "$HOME/.ssh/config"
for body in '{}' '{"other":1}' '{"hosts":7}' ''; do
  printf '%s' "$body" > "$hosts"
  out=$("$script" hosts-suggest)
  check "114 a herdr.json with [$body]" suggests '[["first","ssh config",false]]'
done
for ((i = 0; i < 60000; i++)); do printf 'Host n%s\n' "$i"; done > "$HOME/.ssh/config"
SECONDS=0
out=$("$script" hosts-suggest)
check "114 sixty thousand names: still at most 100" jq -e '.ok and (.hosts | length) == 100' <<<"$out"
check "114 sixty thousand names: in good time" test "$SECONDS" -le 6
for i in {100..260}; do printf 'Host h%s\n' "$i"; done > "$HOME/.ssh/config"
out=$("$script" hosts-suggest)
check "114 at most 100" jq -e '(.hosts | length) == 100 and .hosts[0].name == "h100"' <<<"$out"
{ printf 'Host big\n#'; head -c 1100000 /dev/zero | tr '\0' x; } > "$HOME/.ssh/config"
out=$(FAKE_MACHINES=$machines "$script" hosts-suggest)
check "114 an ssh config too large: the others count" suggests '[["alpha","herdr",false]]'
out=$("$script" --host h1 hosts-suggest)
check "114 not on another host" error_is "the host list is this machine's"
"$script" demo on >/dev/null
: > "$FAKE_LOG"
out=$("$script" hosts-suggest)
check "114 demo: invented names" jq -e '.ok and (.hosts | length) > 0 and all(.hosts[]; .name != "h100")' <<<"$out"
check "114 demo: nothing asked" test ! -s "$FAKE_LOG"
"$script" demo off >/dev/null
rm -rf -- "$HOME/.ssh" "$hosts_dir"
check "114 no run directory left" test -z "$(find "$XDG_RUNTIME_DIR" -maxdepth 1 -name 'nixarchy-herdr.*' -print)"

# Case 115: health. What a host says about its own herdr, checked again here.
reset
# shellcheck disable=SC2317,SC2329 # called through check
health_is() { jq -e --argjson want "$1" '. == $want' <<<"$out"; }
healthy='{"ok":true,"version":"0.9.5","config":"ok","note":""}'
out=$("$script" health)
check "115 here" health_is "$healthy"
export FAKE_SSH_RUN=1
: > "$FAKE_LOG"
out=$("$script" --host h1 health)
check "115 there" health_is "$healthy"
check "115 with the ssh options of every call" test "$(grep -cxE 'BatchMode=yes|ConnectTimeout=4|ForwardAgent=no|ForwardX11=no|ClearAllForwardings=yes|PermitLocalCommand=no' "$FAKE_LOG")" = 6
check "115 and none about host keys" test "$(grep -ci 'hostkey' "$FAKE_LOG")" = 0
check "115 this script, on stdin" grep -qx 'bash -s -- health' "$FAKE_LOG"
issues='config: issues found\n\n  unknown \033[31mkey\a "colour" <b>x</b>\nsecond\n'
out=$(FAKE_CHECK=$issues FAKE_CHECK_RC=1 "$script" --host h1 health)
check "115 issues, and the first reason" health_is '{"ok":true,"version":"0.9.5","config":"issues","note":"unknown [31mkey \"colour\" <b>x</b>"}'
out=$(FAKE_CHECK="config: issues found\n$(printf 'x%.0s' {1..400})" FAKE_CHECK_RC=1 "$script" --host h1 health)
check "115 a long reason is cut" jq -e '(.note | length) == 200' <<<"$out"
for old in "unrecognized subcommand|2" "|0" "config: ok|1" "config: issues found|0"; do
  out=$(FAKE_CHECK=${old%|*} FAKE_CHECK_RC=${old#*|} "$script" --host h1 health)
  check "115 [$old] is not known" health_is '{"ok":true,"version":"0.9.5","config":"unknown","note":""}'
done
out=$(FAKE_VERSION='something <else>' "$script" --host h1 health)
check "115 a version that is none" jq -e '.ok and .version == ""' <<<"$out"
unset FAKE_SSH_RUN
# There without herdr, without jq; and here without herdr.
coreutils=$(dirname "$(readlink -f "$(command -v chmod)")")
mkdir -p "$tmp/there-no-herdr" "$tmp/there-no-jq" "$tmp/here-no-herdr"
for tool in bash jq; do ln -sf "$(command -v "$tool")" "$tmp/there-no-herdr/$tool"; done
ln -sf "$(command -v bash)" "$tmp/there-no-jq/bash"
for tool in bash jq; do ln -sf "$(command -v "$tool")" "$tmp/here-no-herdr/$tool"; done
for there in there-no-herdr there-no-jq; do
  cat > "$tmp/here-no-herdr/ssh" <<FAKE
#!/bin/bash
PATH="$tmp/$there:$coreutils" exec bash -s -- health
FAKE
  chmod +x "$tmp/here-no-herdr/ssh"
  out=$(PATH="$tmp/here-no-herdr:$PATH" "$script" --host h1 health)
  check "115 ${there#there-} there" error_is "h1: ${there#there-no-} is not installed"
done
cat > "$tmp/here-no-herdr/ssh" <<FAKE
#!/bin/bash
PATH="$PATH" exec bash -s -- health
FAKE
out=$(PATH="$tmp/here-no-herdr:$coreutils" "$script" --host h1 health)
check "115 herdr there and not here" health_is "$healthy"
out=$(PATH="$tmp/here-no-herdr:$coreutils" "$script" health)
check "115 here without herdr" error_is "herdr is not installed"
while IFS='|' read -r said want; do
  out=$(FAKE_SSH_RC=255 FAKE_SSH_ERR=$said "$script" --host h1 health)
  check "115 [$said]" error_is "$want"
done <<'REASONS'
Host key verification failed.|h1: host key not accepted
me@h1: Permission denied (publickey).|h1: ssh login refused
ssh: Could not resolve hostname h1|h1: name not found
connect to host h1 port 22: Connection timed out|h1 timed out
secret text|h1 is unreachable
REASONS
while IFS= read -r forged; do
  out=$(FAKE_SSH_OUT=$forged "$script" --host h1 health)
  check "115 forged: ${forged:0:60}" error_is "unexpected output from h1"
done <<'FORGED'

[]
{"ok":true}
{"ok":true,"version":"1","config":"fine","note":""}
{"ok":true,"version":1,"config":"ok","note":""}
{"ok":true,"version":"1","config":"ok","note":[]}
{"ok":true,"version":"1","config":"ok","note":""}{}
{"ok":false,"error":"run this in a terminal"}
FORGED
out=$(FAKE_SSH_OUT='{"ok":true,"version":"9 <b>","config":"issues","note":"a\u0007b\nsecond","sessions":[1],"kind":"app"}' "$script" --host h1 health)
check "115 an answer is cleaned again here" health_is '{"ok":true,"version":"","config":"issues","note":"ab"}'
out=$(FAKE_SSH_OUT=$(jq -nc '{ok: true, version: "1", config: "issues", note: ("y" * 5000)}') "$script" --host h1 health)
check "115 and cut again here" jq -e '(.note | length) == 200' <<<"$out"
out=$(FAKE_SSH_NL=9000000 "$script" --host h1 health)
check "115 too much" jq -e '.ok == false and (.error | startswith("h1 answered with too much"))' <<<"$out"
"$script" demo on >/dev/null
: > "$FAKE_LOG"
out=$("$script" --host h1 health)
check "115 demo" jq -e '.ok and .config == "ok"' <<<"$out"
check "115 demo: nothing asked" test ! -s "$FAKE_LOG"
# Invented agents must not send notifications (#47).
check "116 demo list says so" jq -e '.demo == true' <<<"$("$script" list)"
check "116 demo app-list says so" jq -e '.demo == true' <<<"$("$script" app-list)"
"$script" demo off >/dev/null

# Case 117: herdr's config on a host (#48). "h1" is another temporary home.
far="$tmp/far" conf="$tmp/far/.config/herdr/config.toml"
new_host() { reset; chmod -R u+w "$far" 2>/dev/null || true; rm -rf -- "$far"; mkdir -p "${conf%/*}"
  printf '# old MARKER\n' > "$conf"; export FAKE_SSH_RUN=1 FAKE_SSH_HOME=$far; }
# Whatever is read here is written next, so it has to be in the test's own folder.
far_read() { out=$("$script" --host h1 config-read); state=$(jq -r '.state // ""' <<<"$out")
  case $(jq -r '.real // ""' <<<"$out") in ""|"$tmp"/*) ;; *) echo "FAIL a config outside the test: $out"; exit 1 ;; esac; }
far_write() { out=$("$script" --host h1 config-write "$state" "$tmp/new.toml"); }
leftovers() { find "$far" -name '.config.toml.*'; }
backups() { find "$far" -name '*.bak-*' | sort; }
# kept <case>: nothing on the host changed, and nothing unfinished is left.
kept() { check "host config, $1: the old file stays" test "$(cat "$conf")" = '# old MARKER'
  check "host config, $1: nothing left behind" test -z "$(leftovers)"; }
printf '# new MARKER\n' > "$tmp/new.toml"
sha=$(printf x | sha256sum | cut -c1-64)


# shellcheck disable=SC2016,SC2155,SC2329,SC2030,SC2031 # jq's variables, hooks for later, functions called through check
case_117() {
new_host; chmod 640 "$conf"; far_read
check "117 read" jq -e --arg real "$conf" '.ok and .managed == "" and .real == $real and (.content | @base64d) == "# old MARKER\n"' <<<"$out"
far_write
check "117 saved" jq -e '.ok and .saved' <<<"$out"
check "117 the new file is there" cmp "$tmp/new.toml" "$conf"
check "117 with the old permissions" test "$(stat -c %a "$conf")" = 640
check "117 the backup is named" test "$(jq -r .backup <<<"$out")" = "$(backups)"
check "117 the backup is the old file" test "$(cat "$(backups)")" = '# old MARKER'
check "117 herdr checked these bytes" cmp "$tmp/new.toml" "$FAKE_LOG.bytes"
check "117 in a file beside it, not in place" grep -q '/\.config\.toml\.' "$FAKE_LOG.checked"
check "117 that only the user can read" test "$(cat "$FAKE_LOG.mode")" = 600
check "117 nothing left behind" test -z "$(leftovers)"
check "117 no content in an argument" test -z "$(grep -F -e MARKER -e "$(base64 -w0 < "$tmp/new.toml")" "$FAKE_LOG")"
far_write
check "117 a second save from the old state" error_is "h1: the file changed on the host while you were editing"

# On Ubuntu 26.04 readlink answers an empty name with the current folder.
mkdir -p "$tmp/uutils"; real_readlink=$(command -v readlink)
printf '#!/bin/bash\n[[ -n ${!#} ]] || exec pwd\nexec %q "$@"\n' "$real_readlink" > "$tmp/uutils/readlink"; chmod +x "$tmp/uutils/readlink"
new_host; far_read; PATH="$tmp/uutils:$PATH" far_write
check "117 saved where readlink takes an empty name" jq -e '.ok and .saved' <<<"$out"
# Three saves in one second: the clock stands still.
mkdir -p "$tmp/clock"; printf '#!/bin/sh\necho 20260101T000000Z\n' > "$tmp/clock/date"; chmod +x "$tmp/clock/date"
new_host; for i in 1 2 3; do printf '# %s\n' "$i" > "$conf"; far_read; PATH="$tmp/clock:$PATH" far_write; done
check "117 three saves in one second: three names" diff <(backups) <(printf '%s\n' "$conf.bak-20260101T000000Z"{,-2,-3})
check "117 three saves in one second: each file" test "$(cat "$conf.bak-20260101T000000Z"{,-2,-3})" = $'# 1\n# 2\n# 3'
# Who may read it. A group is needed that is not the user's first one.
second_group=$(id -G | tr ' ' '\n' | grep -vx "$(id -g)" | head -1) || second_group=""
if [[ -n $second_group ]]; then
  new_host; chgrp "$second_group" "$conf"; chmod 640 "$conf"; far_read; far_write
  check "117 the group stays, in the file and the backup" test "$(stat -c '%g %a' "$conf" "$(backups)" | sort -u)" = "$second_group 640"
fi
new_host; chmod 600 "$conf"; far_read; export FAKE_CHECK_HOOK="cp '$conf' '$far/n'; chmod 644 '$far/n'; mv '$far/n' '$conf'"; far_write
check "117 opened up meanwhile: the backup is as private as what was read" test "$(stat -c %a "$(backups)")" = 600
new_host; rm -rf "$far/.config"; far_read
check "117 no file yet" jq -e '.ok and .content == "" and .managed == ""' <<<"$out"
far_write
check "117 no file yet: made, for the user only, without a backup" test "$(stat -c %a "$conf") $(backups | wc -l) $(jq -r .backup <<<"$out")" = "600 0 "
new_host; rm "$conf"; far_read; printf '# mine\n' > "$conf"; far_write
check "117 a file that appeared meanwhile" error_is "h1: the file changed on the host while you were editing"
check "117 a file that appeared meanwhile stays" test "$(cat "$conf")" = '# mine'

# Not accepted.
for how in "FAKE_CHECK=config: issues found\nunknown config key EVIL\e[31m FAKE_CHECK_RC=1" "FAKE_CHECK=usage FAKE_CHECK_RC=2" \
    "FAKE_CHECK=config: ok\n FAKE_CHECK_RC=1" "FAKE_CHECK=config: issues found\n FAKE_CHECK_RC=0" "FAKE_CHECK_SLEEP=20 FAKE_CHECK_RC=0"; do
  new_host; far_read
  [[ $how != FAKE_CHECK=* ]] || export FAKE_CHECK="$(sed 's/^FAKE_CHECK=//; s/ FAKE_CHECK_RC=.*//' <<<"$how")"
  [[ $how != FAKE_CHECK_SLEEP* ]] || export FAKE_CHECK_SLEEP=20
  export FAKE_CHECK_RC="${how##*=}"
  far_write
  check "117 not accepted [${how:0:40}]" jq -e '.refused and .error == "h1: herdr does not accept the new file" and (.reasons | contains("\u001b") | not)' <<<"$out"
  kept "not accepted [${how:0:40}]"
  check "117 not accepted: no backup either" test -z "$(backups)"
done
}
case_117

# Case 118: a config that changed meanwhile, or is not to be edited (#48).
# shellcheck disable=SC2016,SC2155,SC2329,SC2030,SC2031 # jq's variables, hooks for later, functions called through check
case_118() {
# Changed between the read and the write, and between the check and the move.
twin="cp -p '$conf' '$far/twin'; ln -sf '$far/twin' '$conf'"
for change in "printf '# mine\n' > '$conf'" "chmod 600 '$conf'; chmod 604 '$conf'" "cp -p '$conf' '$far/n'; mv '$far/n' '$conf'" "$twin"; do
  for moment in before during; do
    new_host; far_read
    if [[ $moment == before ]]; then eval "$change"; else export FAKE_CHECK_HOOK=$change; fi
    far_write
    check "118 changed $moment [${change:0:24}]" error_is "h1: the file changed on the host while you were editing"
    check "118 changed $moment [${change:0:24}]: that stays" test "$(cat "$conf")" != "$(cat "$tmp/new.toml")"
    check "118 changed $moment [${change:0:24}]: nothing left" test -z "$(leftovers)"
  done
done
new_host; far_read; export FAKE_CHECK_HOOK='printf "# other\n" > "$HERDR_CONFIG_PATH"'; far_write
check "118 a candidate changed after its check" error_is "h1: could not write the config"
kept "a candidate changed after its check"
new_host; far_read; export FAKE_CHECK_SLEEP=2; out=$(HERDR_TEST_CONFIG_DEADLINE=1 "$script" --host h1 config-write "$state" "$tmp/new.toml")
check "118 too late to move" error_is "h1: saving took too long; nothing was changed"
kept "too late to move"

# Not to be edited.
new_host; mkdir -p "$tmp/store2"; cp "$conf" "$tmp/store2/c.toml"; far_read; writable=$state
ln -sf "$tmp/store2/c.toml" "$far/middle"; ln -sf "$far/middle" "$conf"
export HERDR_TEST_STORE="$tmp/store2"; far_read
check "118 managed, through two links" jq -e --arg r "$tmp/store2/c.toml" '.ok and .managed == "nix" and .real == $r' <<<"$out"
far_write
check "118 managed: no write" error_is "h1: the config is managed by NixOS or Home Manager"
state=$writable; far_write
check "118 managed only after the read: no write" error_is "h1: the config is managed by NixOS or Home Manager"
unset HERDR_TEST_STORE
new_host; chmod 400 "$conf"; far_read
check "118 read-only file" jq -e '.managed == "read-only"' <<<"$out"
far_write; check "118 read-only file: no write" error_is "h1: the config is read-only"
new_host; chmod 500 "${conf%/*}"; far_read
check "118 read-only folder" jq -e '.managed == "read-only"' <<<"$out"
far_write; check "118 read-only folder: no write" error_is "h1: the config is read-only"
chmod 700 "${conf%/*}"
mkdir -p "$tmp/owner"; real_stat=$(command -v stat)
printf '#!/bin/bash\n%s "$@" | sed -E "s/^([0-9]+ [0-9]+) [0-9]+ /\\1 4242 /"\n' "$real_stat" > "$tmp/owner/stat"; chmod +x "$tmp/owner/stat"
new_host; out=$(HOME=$far PATH="$tmp/owner:$PATH" "$script" config-read)
check "118 another owner" jq -e '.managed == "read-only"' <<<"$out"
new_host; ln -sf "$far/gone" "$conf"; far_read
check "118 a link to nothing" error_is "h1: the config is a link to a file that is not there"
new_host; rm "$conf"; mkdir "$conf"; far_read
check "118 a folder" error_is "h1: the config is not a regular file"

# Text only, on both sides.
bad() { local want=$1; new_host; cp "$tmp/bad" "$conf"; far_read; check "118 [$want]" error_is "h1: $want"
  cp "$conf" "$tmp/bad.toml"; new_host; far_read; : > "$FAKE_LOG"
  out=$("$script" --host h1 config-write "$state" "$tmp/bad.toml"); check "118 sending [$want]" error_is "$want"
  check "118 sending [$want]: nothing sent" test ! -s "$FAKE_LOG"; }
head -c 262145 /dev/zero | tr '\0' x > "$tmp/bad"; bad "the config is too large"
printf 'a\xff\n' > "$tmp/bad"; bad "the config is not UTF-8 text"
for bytes in '\xf5\x80\x80\x80' '\xf4\x90\x80\x80' '\xed\xa0\x80' '\xc0\xaf'; do
  printf 'a%b\n' "$bytes" > "$tmp/bad"; bad "the config is not UTF-8 text"; done
printf 'a\e[2Jb\n' > "$tmp/bad"; bad "the config has control characters in it"
printf 'a\0b\n' > "$tmp/bad"; bad "the config has control characters in it"
printf 'a\xc2\x9bb\n' > "$tmp/bad"; bad "the config has control characters in it"
new_host; far_read; printf 'a = 1\r\n\t# \xc3\xa9 no last line break' > "$tmp/odd.toml"
out=$("$script" --host h1 config-write "$state" "$tmp/odd.toml")
check "118 carriage return, tab and no last line break arrive" cmp "$tmp/odd.toml" "$conf"
new_host; far_read; head -c 262144 /dev/zero | tr '\0' x > "$tmp/big.toml"
out=$("$script" --host h1 config-write "$state" "$tmp/big.toml")
check "118 256 KB arrive" cmp "$tmp/big.toml" "$conf"
far_read; check "118 256 KB come back" test "$(jq -r .content <<<"$out" | base64 -d | wc -c)" = 262144
}
case_118

# Case 119: a host that lies, a connection that breaks, two writers (#48).
# shellcheck disable=SC2016,SC2155,SC2329,SC2030,SC2031 # jq's variables, hooks for later, functions called through check
case_119() {
# A host that lies. Each has to be refused as a whole.
good=$(jq -nc --arg s "$sha" '{ok: true, state: $s, sha: $s, there: true, real: "/c", managed: "", content: "eA=="}')
reset; out=$(FAKE_SSH_OUT=$good "$script" --host h1 config-read)
check "119 the forged answers start from a good one" jq -e .ok <<<"$out"
for forge in '.sha = "x"' '.state = "$(id)"' '.managed = "EVIL"' '.content = "eQ=="' '.content = 1' '.content = "G1sySg=="' \
    '., .' '[.]' 'del(.real)' '.there = 1' '{ok: false, error: "EVIL"}' '{ok: true, saved: true, backup: "/b"}'; do
  out=$(FAKE_SSH_OUT=$(jq -c "$forge" <<<"$good") "$script" --host h1 config-read)
  check "119 forged [$forge]" error_is "unexpected output from h1"
done
out=$(FAKE_SSH_OUT=$(jq -c '.real = "/c\u001b[2J\nEVIL"' <<<"$good") "$script" --host h1 config-read)
check "119 a path is cleaned" jq -e '.real == "/c[2J"' <<<"$out"

# What arrives in part. The script's last case starts only at its esac.
sent() { { printf 'HERDR_NEW_CONFIG='; base64 -w0 < "$tmp/new.toml"; printf '\n'; cat "$script"; } | wc -c; }
total=$(sent)
unknown() { jq -e --argjson p "$1" '.ok == false and .unknown and .placed == $p' <<<"$out"; }
for cut in 10 25 2000 $((total - 6)); do
  new_host; far_read; out=$(FAKE_SSH_CUT=$cut "$script" --host h1 config-write "$state" "$tmp/new.toml")
  check "119 cut at $cut of $total: unknown" unknown false
  kept "cut at $cut"
done
new_host; far_read; out=$(FAKE_SSH_CUT=$((total - 1)) "$script" --host h1 config-write "$state" "$tmp/new.toml")
check "119 only the last line break missing: saved" jq -e .saved <<<"$out"

new_host; far_read; out=$(FAKE_SSH_LOSE=1 "$script" --host h1 config-write "$state" "$tmp/new.toml")
check "119 saved, but the answer is lost" unknown true
check "119 saved, but the answer is lost: no backup is claimed" jq -e 'has("backup") | not' <<<"$out"
new_host; far_read; out=$(FAKE_SSH_LOSE=2 "$script" --host h1 config-write "$state" "$tmp/new.toml")
check "119 still running when we look: could not tell" unknown false
check "119 still running when we look: it may finish" jq -e '.error | contains("may still finish")' <<<"$out"
for ((i = 0; i < 100; i++)); do cmp -s "$tmp/new.toml" "$conf" && break; sleep 0.1; done
check "119 and it did" cmp "$tmp/new.toml" "$conf"
# Whoever reports to a closed connection still cleans up.
new_host; far_read; export FAKE_CHECK_HOOK="printf '# mine\n' > '$conf'"
out=$(FAKE_SSH_LOSE=5 "$script" --host h1 config-write "$state" "$tmp/new.toml")
check "119 refused with nobody listening: nothing left behind" test -z "$(leftovers)"
# An empty file and no file have the same bytes.
new_host; rm "$conf"; far_read; : > "$tmp/empty.toml"
out=$(FAKE_SSH_LOSE=3 "$script" --host h1 config-write "$state" "$tmp/empty.toml")
check "119 an empty file that was never made is not in place" unknown false
new_host; far_read; out=$(FAKE_SSH_LOSE=4 "$script" --host h1 config-write "$state" "$tmp/new.toml")
check "119 saved, with far too much for an answer" unknown true
reset; out=$(FAKE_SSH_RC=255 "$script" --host h1 config-write "$sha" "$tmp/new.toml")
check "119 no connection at all" unknown false

# The receiving side is no command for a person.
new_host
out=$(HOME=$far HERDR_NEW_CONFIG=eA== "$script" config-receive "$sha" "$sha")
check "119 config-receive from a file" error_is "config-receive is for config-write only"
out=$(HOME=$far bash -s -- config-receive "$sha" "$sha" < "$script")
check "119 config-receive without a file in front" error_is "config-receive is for config-write only"
out=$("$script" config-write "$sha" "$tmp/new.toml")
check "119 config-write without a host" error_is "config-write needs --host"
receive() { { printf 'HERDR_NEW_CONFIG=%s\n' "$1"; cat "$script"; } | HOME=$far bash -s -- config-receive "$2" "$3"; }
far_read
out=$(receive 'eA==' "$state" "$(printf y | sha256sum | cut -c1-64)")
check "119 other bytes than announced" error_is "the new file did not arrive whole"
kept "other bytes than announced"

# One writer at a time, and a killed one holds nothing up.
new_host; far_read; mkdir -p "$far/.cache/omarchy-herdr"; chmod 700 "$far/.cache/omarchy-herdr"
exec 8> "$far/.cache/omarchy-herdr/config.lock"; flock 8; far_write
check "119 a second writer" error_is "h1: another change is being saved; try again"
kept "a second writer"
exec 8>&-
# Every process above the fake herdr that is the script on the host.
export FAKE_CHECK_HOOK='p=$$; while p=$(ps -o ppid= -p "$p" | tr -d " ") && [[ -n $p && $p != 1 ]]; do
  [[ $(tr "\0" " " < "/proc/$p/cmdline") != "bash -s -- config-receive"* ]] || all="${all-} $p"; done; kill -9 $all'
far_write; check "119 a killed writer: unknown" unknown false
check "119 a killed writer: the old file" test "$(cat "$conf")" = '# old MARKER'
unset FAKE_CHECK_HOOK; far_write
check "119 after a killed writer" jq -e .saved <<<"$out"

# A backup that cannot be finished never gets its name.
mkdir -p "$tmp/nocat"; printf '#!/bin/bash\nif [[ $* == *config.old* ]]; then printf "#"; exit 1; fi\nexec %s "$@"\n' "$(command -v cat)" > "$tmp/nocat/cat"; chmod +x "$tmp/nocat/cat"
new_host; far_read; out=$(PATH="$tmp/nocat:$PATH" "$script" --host h1 config-write "$state" "$tmp/new.toml")
check "119 no whole backup, no save" error_is "h1: could not keep a backup"
kept "no whole backup"; check "119 no part of a backup" test -z "$(backups)"

# The three places herdr reads from.
new_host; mkdir -p "$tmp/xdg/herdr"; printf 'xdg' > "$tmp/xdg/herdr/config.toml"; printf 'env' > "$tmp/env.toml"
out=$(HOME=$far XDG_CONFIG_HOME="$tmp/xdg" "$script" config-read); check "119 XDG_CONFIG_HOME" jq -e '(.content | @base64d) == "xdg"' <<<"$out"
out=$(HOME=$far XDG_CONFIG_HOME="$tmp/xdg" HERDR_CONFIG_PATH="$tmp/env.toml" "$script" config-read)
check "119 HERDR_CONFIG_PATH" jq -e '(.content | @base64d) == "env"' <<<"$out"
"$script" demo on >/dev/null; : > "$FAKE_LOG"
for c in "config-read" "config-write $sha $tmp/new.toml"; do
  # shellcheck disable=SC2086 # two arguments
  out=$("$script" --host h1 $c); check "119 demo: $c" error_is "the demo is on"
done
check "119 demo: nothing asked" test ! -s "$FAKE_LOG"
"$script" demo off >/dev/null
reset
}
case_119

# Case 120: the edit in a terminal (#48). `script` gives it one; what is typed comes in on stdin.
# shellcheck disable=SC2016,SC2329,SC2030,SC2031 # as in case 117
case_120() {
local shown asked copies="$HOME/.cache/omarchy-herdr/config"
printf '#!/bin/bash\nprintf "editor %%s\\n" "$*" >> "$FAKE_LOG"\neval "${FAKE_EDIT-}"\n' > "$tmp/bin/fake-editor"; chmod +x "$tmp/bin/fake-editor"
export EDITOR='fake-editor --flag'; unset VISUAL
# type_in <keys...>: runs the edit with these lines typed, then Ctrl-D for every question left.
# The input stays open a while after them: `script` waits two seconds when it ends.
type_in() { shown=$(in_terminal < <(for line in "$@"; do printf '%s\n' "$line"; done; printf '\4\4\4\4'; exec sleep 9) | tr -d '\r'); }
in_terminal() { timeout 30 script -qec "$script --host h1 config-edit" /dev/null; }
saves() { grep -c 'config-receive' "$FAKE_LOG" || true; }
says() { check "120 $1" grep -qF -- "$2" <<<"$shown" || printf '  got: %s\n' "$shown"; }
fresh() { new_host; rm -rf -- "$copies"; export FAKE_EDIT='printf "# new MARKER\n" > "$2"'; }

fresh; type_in y ''
says "the difference: old" '-# old MARKER'; says "the difference: new" '+# new MARKER'
says "the question" 'Save this on h1? [y/N]'; says "the backup" "The old file is $(backups)"; says "the next step" 'herdr server reload-config'
check "120 saved" cmp "$tmp/new.toml" "$conf"
check "120 one save" test "$(saves)" = 1
check "120 the editor, with its argument and the private copy" grep -q "^editor --flag $copies/h1\.[A-Za-z0-9]*/config.toml$" "$FAKE_LOG"
check "120 the copy is gone after a save" test -z "$(find "$copies" -type f)"
check "120 no content in an argument" test -z "$(grep -F MARKER "$FAKE_LOG")"
for asked in '' n x; do
  fresh; type_in "$asked" ''
  check "120 answer [$asked]: not saved" test "$(saves) $(cat "$conf")" = '0 # old MARKER'
  check "120 answer [$asked]: the copy is kept" cmp "$tmp/new.toml" "$(find "$copies" -name config.toml)"
  check "120 the copy is named last [$asked]" grep -qF "Your copy: $(find "$copies" -name config.toml)" <<<"$shown"
  check "120 and only for the user [$asked]" test -z "$(find "$copies" -perm /077)"
done
fresh; type_in; check "120 the input ends at the question" test "$(saves) $(find "$copies" -name config.toml | wc -l)" = '0 1'
fresh; export FAKE_EDIT=:; type_in '' q ''
says "nothing changed" 'Nothing has changed yet.'
check "120 nothing changed: no question, no save, no copy" test "$(saves) $(grep -c 'Save this' <<<"$shown") $(find "$copies" -type f | wc -l)" = '0 0 0'
fresh; export FAKE_EDIT=:; type_in; check "120 the input ends while nothing changed" test "$(saves)" = 0
# An editor that returns at once and saves later.
fresh; export FAKE_EDIT='(sleep 1; printf "# new MARKER\n" > "$2") >/dev/null 2>&1 &'
shown=$(in_terminal < <(sleep 2; printf '\n'; sleep 0.5; printf 'y\n\n'; exec sleep 9))
check "120 an editor with its own window" cmp "$tmp/new.toml" "$conf"
# An editor's own files are not ours to delete.
fresh; export FAKE_EDIT='printf "# new MARKER\n" > "$2"; printf x > "$2~"'; type_in y ''
says "files of the editor" 'Your editor left files in'
check "120 files of the editor stay, the copy does not" test "$(find "$copies" -type f -printf '%f\n')" = 'config.toml~'
# No difference on screen, no question.
mkdir -p "$tmp/nodiff"; printf '#!/bin/sh\nexit 2\n' > "$tmp/nodiff/diff"; chmod +x "$tmp/nodiff/diff"
fresh; PATH="$tmp/nodiff:$PATH" type_in y ''
says "no difference to show" 'Could not show the difference'
check "120 no difference to show: no question, no save, the copy kept" test "$(grep -c 'Save this' <<<"$shown") $(saves) $(find "$copies" -name config.toml | wc -l)" = '0 0 1'
# And one that saves again while the question is open.
fresh; export FAKE_EDIT='printf "# new MARKER\n" > "$2"; (sleep 1.5; printf "# LATER\n" > "$2") >/dev/null 2>&1 &'
shown=$(in_terminal < <(sleep 4; printf 'y\n\n'; exec sleep 9) | tr -d '\r')
check "120 what was shown is what is saved" cmp "$tmp/new.toml" "$conf"
says "the later edit is not saved" 'Your copy has changed since'
check "120 the later edit is kept" grep -qx '# LATER' "$(find "$copies" -name config.toml)"

fresh; export FAKE_CHECK='config: issues found\nunknown config key x\xe2\x80\xae\n' FAKE_CHECK_RC=1; type_in y n ''
says "refused: the reason, with what turns text made visible" 'unknown config key x<text direction>'
check "120 refused: the editor opened once, the copy is kept" test "$(grep -c '^editor' "$FAKE_LOG") $(find "$copies" -name config.toml | wc -l)" = '1 1'
fresh; export FAKE_CHECK='config: issues found\n' FAKE_CHECK_RC=1; type_in y '' n
check "120 refused: edit again" test "$(grep -c '^editor' "$FAKE_LOG") $(saves)" = '2 1'
fresh; export FAKE_CHECK='config: issues found\n' FAKE_CHECK_RC=1; type_in y
check "120 refused: the input ends" test "$(grep -c '^editor' "$FAKE_LOG")" = 1
fresh; export FAKE_EDIT='printf "a\e[2Jb\n" > "$2"'; type_in n ''
check "120 control characters are not shown or sent" test "$(saves) $(grep -c $'\e\\[2J' <<<"$shown")" = '0 0'
fresh; export FAKE_EDIT='printf "a\r\xe2\x80\xaeb\n" > "$2"'
shown=$(in_terminal < <(printf 'n\n\n'; exec sleep 9))
says "what could hide a change is made visible" '+a^M<text direction>b'
fresh; export FAKE_EDIT="printf '# new MARKER\n' > \"\$2\"; printf '# mine\n' > '$conf'"; type_in y ''
says "changed on the host" 'the file changed on the host while you were editing'
check "120 changed on the host: that stays, and so does the copy" test "$(cat "$conf") $(find "$copies" -name config.toml | wc -l)" = '# mine 1'
fresh; export FAKE_SSH_LOSE=1; type_in y ''
says "no answer" 'the new file is in place'; check "120 no answer: the copy is kept" test "$(find "$copies" -name config.toml | wc -l)" = 1

# The terminal is closed at the question.
fresh; script -qefc "$script --host h1 config-edit" "$tmp/closed" < <(exec sleep 20) >/dev/null 2>&1 &
bg+=("$!"); local term
for ((i = 0; i < 100; i++)); do grep -qF 'Save this' "$tmp/closed" 2>/dev/null && break; sleep 0.1; done
term=$("$FAKE_REAL_PGREP" -f "script -qefc $script --host h1" | head -1); kill -HUP "$term"; sleep 1
check "120 closed at the question: the script is gone" test -z "$("$FAKE_REAL_PGREP" -f "^/bin/bash $script --host h1 config-edit")"
check "120 closed at the question: nothing saved, the copy kept" test "$(saves) $(find "$copies" -name config.toml | wc -l)" = '0 1'
rm -f -- "$tmp/closed"

# Managed: shown, and nothing else.
printf '#!/bin/bash\nprintf "pager %%s|%%s|%%s\\n" "${LESS-}" "${LESSOPEN-}" "$LESSSECURE" >> "$FAKE_LOG"; cat -- "${@: -1}"\n' > "$tmp/bin/less"; chmod +x "$tmp/bin/less"
fresh; mkdir -p "$tmp/store3"; cp "$conf" "$tmp/store3/c.toml"; ln -sf "$tmp/store3/c.toml" "$conf"
export HERDR_TEST_STORE="$tmp/store3" LESS=-R LESSOPEN='|evil %s'; type_in '' ''; unset HERDR_TEST_STORE LESS LESSOPEN
says "managed: the reason" 'managed by NixOS or Home Manager'; says "managed: the origin" "The file is $tmp/store3/c.toml"; says "managed: the content" '# old MARKER'
check "120 managed: a tame pager" grep -qx 'pager ||1' "$FAKE_LOG"
check "120 managed: no editor and no save" test "$(grep -c '^editor' "$FAKE_LOG") $(saves)" = '0 0'
rm -f -- "$tmp/bin/less"
reset; export FAKE_SSH_RC=255 FAKE_SSH_ERR='Permission denied (publickey).'; type_in ''
says "a host that refuses" 'h1: ssh login refused'
"$script" demo on >/dev/null; reset; type_in ''; says "demo" 'This is the demo'; check "120 demo: nothing asked" test ! -s "$FAKE_LOG"
out=$("$script" --host h1 config-open); check "120 demo: no terminal" error_is "the demo is on"
"$script" demo off >/dev/null

# Opening the terminal.
reset; out=$(FAKE_TERM_SLEEP=2 "$script" --host h1 config-open)
check "120 a terminal opens" jq -e '. == {ok: true}' <<<"$out"
check "120 one terminal" test "$(grep -c '^foot-launched' "$FAKE_LOG")" = 1
out=$(FAKE_FOOT_RC=1 "$script" --host h1 config-open); check "120 a terminal that ends at once" error_is "the terminal exited at once"
out=$("$script" config-open); check "120 no host" error_is "config-open needs --host"
out=$("$script" --host h1 config-edit </dev/null); check "120 not in a terminal" error_is "config-edit needs a terminal"
# Its window is no session's, also for a host with herdr's own name.
reset; export FAKE_SESSIONS='[{"name":"default","default":true,"running":true,"session_dir":"/nonexistent"}]'
fake_client herdr-sessions --host herdr config-edit; fake_windows "${bg[-1]}" 1
out=$("$script" list); check "120 the window is not taken for a session" jq -e '.sessions | map([.name, .windowAddress]) == [["default", ""]]' <<<"$out"
stop_bg; reset
}
case_120

exit "$failed"
