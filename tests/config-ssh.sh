#!/usr/bin/env bash
# config-read and config-write over a real ssh connection (#48): an sshd of this
# test's own, as this user, on a loopback port, with its own keys. For that sshd the
# user's home is a temporary folder and the login shell is sh (bubblewrap puts another
# /etc/passwd in place), and every command starts with an empty environment. So no file
# of the user's is read or written. Needs sshd and bwrap: it runs locally, not in CI.
set -euo pipefail
here=$(cd "$(dirname "$0")/.." && pwd)
script=$here/bin/herdr-sessions
sshd=$(command -v sshd) || { echo "SKIP: no sshd found; this proves nothing"; exit 0; }
command -v bwrap >/dev/null || { echo "SKIP: no bwrap found; this proves nothing"; exit 0; }
real_ssh=$(command -v ssh)
tmp=$(mktemp -d); pid=""
finish() {
  "$tmp/bin/ssh" -O exit -o "ControlPath=$tmp/run/nixarchy-herdr-%C" box >/dev/null 2>&1 || true
  [[ ! -s $tmp/sshd.pid ]] || { pkill -P "$(<"$tmp/sshd.pid")"; kill "$(<"$tmp/sshd.pid")"; } 2>/dev/null || true
  [[ -z $pid ]] || { kill "$pid"; wait "$pid"; } 2>/dev/null || true
  rm -rf -- "$tmp"
}
trap finish EXIT
mkdir -p "$tmp/bin" "$tmp/farbin" "$tmp/far" "$tmp/home" "$tmp/run"; chmod 700 "$tmp/run"
ssh-keygen -q -t ed25519 -N '' -f "$tmp/hostkey"; ssh-keygen -q -t ed25519 -N '' -f "$tmp/key"

cat > "$tmp/farbin/herdr" <<'FAKE'
#!/usr/bin/env bash
[[ "$1 $2" == "config check" ]] || exit 1
[[ ! -e $HOME/hold ]] || { touch "$HOME/checking"; while [[ -e $HOME/hold ]]; do sleep 0.1; done; }
if grep -q nope "$HERDR_CONFIG_PATH"; then printf 'config: issues found\nunknown config key nope\n'; exit 1; fi
echo 'config: ok'
FAKE
cat > "$tmp/enter" <<ENTER
#!$(command -v bash)
printf '%s|%s' "\$HOME" "\$SHELL" > "$tmp/login"
. "$tmp/far-env"
exec env -i HOME="$tmp/far" PATH="$tmp/farbin:$PATH" "\${extra[@]}" bash -c "\$SSH_ORIGINAL_COMMAND"
ENTER
chmod +x "$tmp/farbin/herdr" "$tmp/enter"
echo 'extra=(X=1)' > "$tmp/far-env"
cp "$tmp/key.pub" "$tmp/authorized"
printf '%s:x:%s:%s::%s:/bin/sh\n' "$(id -un)" "$(id -u)" "$(id -g)" "$tmp/far" > "$tmp/passwd"
apart=(bwrap --dev-bind / / --ro-bind "$tmp/passwd" /etc/passwd)
# Where a daemon answers for /etc/passwd, it must not be asked.
[[ ! -d /run/nscd ]] || apart+=(--tmpfs /run/nscd)
for ((try = 0; try < 5; try++)); do
  port=$((20000 + RANDOM % 20000))
  printf '%s\n' "ListenAddress 127.0.0.1" "Port $port" "HostKey $tmp/hostkey" "PidFile $tmp/sshd.pid" "UsePAM no" "StrictModes no" \
    "AuthorizedKeysFile $tmp/authorized" "PasswordAuthentication no" "KbdInteractiveAuthentication no" \
    "ForceCommand $tmp/enter" > "$tmp/sshd_config"
  "${apart[@]}" "$sshd" -D -e -f "$tmp/sshd_config" 2> "$tmp/sshd.log" & pid=$!
  for ((i = 0; i < 30; i++)); do grep -q 'Server listening' "$tmp/sshd.log" && break 2; kill -0 "$pid" 2>/dev/null || break; sleep 0.1; done
  kill "$pid" 2>/dev/null || true; wait "$pid" 2>/dev/null || true; pid=""
done
[[ -n $pid ]] || { cat "$tmp/sshd.log"; echo "FAIL: sshd did not start"; exit 1; }
printf '[127.0.0.1]:%s %s\n' "$port" "$(cut -d ' ' -f 1,2 "$tmp/hostkey.pub")" > "$tmp/known"
printf '%s\n' "Host box" "  HostName 127.0.0.1" "  Port $port" "  IdentityFile $tmp/key" "  IdentitiesOnly yes" "  IdentityAgent none" \
  "  UserKnownHostsFile $tmp/known" "  GlobalKnownHostsFile /dev/null" "  StrictHostKeyChecking yes" > "$tmp/ssh_config"
printf '#!/usr/bin/env bash\nexec %q -F %q "$@"\n' "$real_ssh" "$tmp/ssh_config" > "$tmp/bin/ssh"; chmod +x "$tmp/bin/ssh"

export HOME=$tmp/home XDG_RUNTIME_DIR=$tmp/run PATH="$tmp/bin:$PATH"
unset XDG_CACHE_HOME XDG_CONFIG_HOME HERDR_CONFIG_PATH
failed=0
check() { local name=$1; shift; if "$@" >/dev/null 2>&1; then echo "ok $name"; else echo "FAIL $name: ${out-}"; failed=1; fi; }
get() { out=$("$script" --host box config-read); state=$(jq -r '.state // ""' <<<"$out"); }
put() { out=$("$script" --host box config-write "$state" "$1"); }
is() { jq -e "$1" <<<"$out"; }

# Where the other side reads and writes, before anything is written there.
seen=$(ssh box 'printf "%s|%s|%s" "$HOME" "${XDG_CONFIG_HOME-}${HERDR_CONFIG_PATH-}${XDG_CACHE_HOME-}" "$(command -v herdr)"')
[[ $seen == "$tmp/far||$tmp/farbin/herdr" ]] || { echo "FAIL: not in the test's own folder: $seen"; exit 1; }
[[ $(<"$tmp/login") == "$tmp/far|/bin/sh" ]] || { echo "FAIL: the login was the user's own: $(<"$tmp/login")"; exit 1; }
printf 'a = 1\n' > "$tmp/new"; printf 'nope = 1\n' > "$tmp/bad"

for place in default xdg env; do
  case $place in
    default) conf=$tmp/far/.config/herdr/config.toml ;;
    xdg) conf=$tmp/far/xdg/herdr/config.toml; echo "extra=(XDG_CONFIG_HOME=$tmp/far/xdg)" > "$tmp/far-env" ;;
    env) conf=$tmp/far/own.toml; echo "extra=(HERDR_CONFIG_PATH=$tmp/far/own.toml)" > "$tmp/far-env" ;;
  esac
  mkdir -p "${conf%/*}"; printf '# old\n' > "$conf"
  get; [[ $(jq -r .real <<<"$out") == "$conf" ]] || { echo "FAIL: $place reads $out"; exit 1; }
  put "$tmp/new"
  check "$place: saved" is '.saved'
  check "$place: the new file" cmp "$tmp/new" "$conf"
  check "$place: the backup" test "$(cat "$(jq -r .backup <<<"$out")")" = '# old'
done
echo 'extra=(X=1)' > "$tmp/far-env"; conf=$tmp/far/.config/herdr/config.toml
get; put "$tmp/bad"
check "refused by herdr" is '.refused and (.reasons | contains("unknown config key nope"))'
check "refused by herdr: unchanged" cmp "$tmp/new" "$conf"
head -c 262144 /dev/zero | tr '\0' x > "$tmp/big"; get; put "$tmp/big"
check "256 KB" cmp "$tmp/big" "$conf"
get; printf '# mine\n' > "$conf"; put "$tmp/new"
check "changed meanwhile" is '.error == "box: the file changed on the host while you were editing"'
check "changed meanwhile: that stays" test "$(cat "$conf")" = '# mine'

# The connection ends while the other side is checking the file; it goes on, or not.
get; touch "$tmp/far/hold"
"$script" --host box config-write "$state" "$tmp/new" > "$tmp/answer" & writer=$!
for ((i = 0; i < 80; i++)); do [[ -e $tmp/far/checking ]] && break; sleep 0.1; done
check "the check has begun" test -e "$tmp/far/checking"
pkill -P "$(<"$tmp/sshd.pid")"
wait "$writer"; out=$(<"$tmp/answer")
check "connection lost: could not tell" is '.ok == false and .unknown and (.placed | not) and (has("backup") | not)'
check "connection lost: the old file is whole" test "$(cat "$conf")" = '# mine'
rm -f -- "$tmp/far/hold"
for ((i = 0; i < 100; i++)); do pgrep -f "bash -s -- config-receive $state" >/dev/null || break; sleep 0.1; done
check "afterwards: one whole file, old or new" bash -c 'cmp -s "$1" "$2" || [[ $(cat "$2") == "# mine" ]]' _ "$tmp/new" "$conf"
check "afterwards: nothing unfinished" test -z "$(find "$tmp/far" -name '.config.toml.*')"
get; put "$tmp/new"
check "and the next save works" bash -c 'jq -e .saved <<<"$1" && cmp "$2" "$3"' _ "$out" "$tmp/new" "$conf"
exit "$failed"
