#!/usr/bin/env bash
# fleet's tests. Every case runs with a throwaway HOME under the system temp directory and fake ssh tools that
# record what fleet asked for, so nothing reaches a real machine. The tmux cases run the remote command locally,
# on a private tmux socket, and are skipped when tmux is not installed.
#
#   tests/run.sh                    with the bash on PATH
#   FLEET_BASH=/bin/bash tests/run.sh   with another bash (macOS ships 3.2)
#   FLEET=/path/to/fleet tests/run.sh   against another copy of the script
set -uo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
FLEET="${FLEET:-$ROOT/bin/fleet}"
FLEET_BASH="${FLEET_BASH:-bash}"
PASS=0
FAIL=0
SKIP=0

TMP_ROOT="${TMPDIR:-/tmp}"
TMP_ROOT="${TMP_ROOT%/}"
WORK="$(mktemp -d "$TMP_ROOT/fleet-tests.XXXXXX")"
# tmux sockets have a short path limit (about 100 bytes) that macOS's temp directory alone nearly fills.
TMUX_ROOT="$(mktemp -d /tmp/fleet-tmux.XXXXXX)"
# The cleanup deletes recursively, so it only ever touches the directories mktemp just made.
cleanup() {
  local d
  for d in "$WORK" "$TMUX_ROOT"; do
    case "$d" in
      "$TMP_ROOT"/fleet-tests.*|/tmp/fleet-tmux.*) rm -rf -- "$d";;
      *) echo "tests: not deleting '$d': mktemp did not make it" >&2;;
    esac
  done
}
trap cleanup EXIT

# --- fake tools -------------------------------------------------------------------------------------------------

STUBS="$WORK/bin"
mkdir -p "$STUBS"

# ssh: logs its arguments. -G prints the node's HostName like the real one; FAKE_SSH_FAIL makes it fail to
# connect; FAKE_SSH_EXEC runs the remote command here, which is how the tmux cases see real behavior.
cat > "$STUBS/ssh" <<'EOF'
#!/usr/bin/env bash
echo "ssh $*" >> "$LOG"
for a in "$@"; do
  if [[ "$a" == -G ]]; then
    awk '/HostName/{print "hostname " $2; exit}' "$HOME/.ssh/config.d/fleet-${!#}"
    exit 0
  fi
done
if [[ -n "${FAKE_SSH_FAIL:-}" ]]; then echo "ssh: connect to host: Connection refused" >&2; exit 255; fi
if [[ -n "${FAKE_SSH_EXEC:-}" ]]; then exec bash -c "${!#}"; fi
if [[ -n "${FAKE_SSH_HOLD:-}" ]]; then echo $$ > "$(dirname "$LOG")/ssh.pid"; exec sleep 30; fi
exit 0
EOF

cat > "$STUBS/ssh-copy-id" <<'EOF'
#!/usr/bin/env bash
echo "ssh-copy-id $*" >> "$LOG"
exit "${FAKE_COPY_RC:-0}"
EOF

for opener in open xdg-open; do
  printf '#!/usr/bin/env bash\necho "open $*" >> "$LOG"\n' > "$STUBS/$opener"
done

# The node's login shell: runs the command without -l, so the stubs stay first on PATH.
printf '#!/usr/bin/env bash\nexec bash -c "$2"\n' > "$STUBS/shell"
# The macOS keychain check must not reach the real keychain.
printf '#!/usr/bin/env bash\nexit 0\n' > "$STUBS/security"
chmod +x "$STUBS"/*

# --- helpers ----------------------------------------------------------------------------------------------------

CASE=""
OUT=""
RC=0

# Starts a case with an empty HOME that already has a fleet key, so add never runs ssh-keygen.
new_case() {
  CASE="$1"
  CASE_DIR="$WORK/case-$((PASS + FAIL + SKIP))"
  CASE_TMUX="$TMUX_ROOT/$((PASS + FAIL + SKIP))"
  mkdir -p "$CASE_DIR/home/.ssh/config.d" "$CASE_TMUX"
  : > "$CASE_DIR/home/.ssh/id_ed25519_fleet"
  : > "$CASE_DIR/home/.ssh/id_ed25519_fleet.pub"
  LOG="$CASE_DIR/log"
  : > "$LOG"
}

# Runs fleet in the case's HOME; extra VAR=value words before the arguments set the environment.
# A UTF-8 locale, as on most desktops: there bash 3.2 reads a non-ASCII byte right after $var as part of its name.
fleet() {
  local env=()
  while [[ $# -gt 0 && "$1" == *=* && "$1" != -* ]]; do env+=("$1"); shift; done
  OUT="$(env -u TMUX HOME="$CASE_DIR/home" PATH="$STUBS:$PATH" SHELL="$STUBS/shell" LOG="$LOG" \
    TMUX_TMPDIR="$CASE_TMUX" USER=tester FLEET_LANG=en LC_ALL=C.UTF-8 ${env[@]+"${env[@]}"} \
    "$FLEET_BASH" "$FLEET" "$@" 2>&1 </dev/null)"
  RC=$?
}

node_file() { echo "$CASE_DIR/home/.ssh/config.d/fleet-$1"; }
tmux_here() { env -u TMUX TMUX_TMPDIR="$CASE_TMUX" tmux "$@"; }
has_session() { tmux_here has-session -t "=$1" 2>/dev/null; }

check() {
  local desc="$1"; shift
  if "$@"; then
    PASS=$((PASS + 1))
  else
    FAIL=$((FAIL + 1))
    printf 'FAIL  %s: %s\n' "$CASE" "$desc"
    printf '      rc=%s\n' "$RC"
    [[ -n "$OUT" ]] && printf '%s\n' "$OUT" | sed 's/^/      | /'
  fi
}
skip() { SKIP=$((SKIP + 1)); printf 'skip  %s: %s\n' "$CASE" "$1"; }

ok() { [[ "$RC" -eq 0 ]]; }
failed() { [[ "$RC" -ne 0 ]]; }
says() { grep -qF -- "$1" <<<"$OUT"; }
logged() { grep -qF -- "$1" "$LOG"; }
not() { ! "$@"; }
exists() { [[ -f "$1" ]]; }

sha256_of() {
  if command -v sha256sum >/dev/null 2>&1; then sha256sum "$1"; else shasum -a 256 "$1"; fi | awk '{print $1}'
}

# Lays out what a release publishes (fleet, its checksum, the installer) in the case's directory, reachable as a
# file:// URL. A version argument stamps that version into the released fleet.
RELEASE=""
make_release() {
  RELEASE="$CASE_DIR/release"
  mkdir -p "$RELEASE"
  sed "s/^VERSION=.*/VERSION=\"${1:-0.0.1}\"/" "$ROOT/bin/fleet" > "$RELEASE/fleet"
  echo "$(sha256_of "$RELEASE/fleet")  fleet" > "$RELEASE/fleet.sha256"
  cp "$ROOT/install.sh" "$RELEASE/install.sh"
}

# Runs the installer the way «curl … | bash» does: from stdin, with no script file and no clone around it.
install_piped() {
  OUT="$(env HOME="$CASE_DIR/home" PATH="$STUBS:$PATH" FLEET_RELEASE_URL="file://$RELEASE" \
    "$FLEET_BASH" < "$ROOT/install.sh" 2>&1)"
  RC=$?
}

# Runs the fleet the installer copied, not the clone's.
installed_fleet() {
  OUT="$(env HOME="$CASE_DIR/home" PATH="$STUBS:$PATH" FLEET_LANG=en FLEET_RELEASE_URL="file://$RELEASE" \
    "$FLEET_BASH" "$CASE_DIR/home/.local/bin/fleet" "$@" 2>&1 </dev/null)"
  RC=$?
}

# --- add, list, remove ------------------------------------------------------------------------------------------

new_case "add writes the node and installs the key"
fleet add box 10.0.0.5 --user me --port 2222
check "exits 0" ok
check "writes HostName" grep -qx '  HostName 10.0.0.5' "$(node_file box)"
check "writes User" grep -qx '  User me' "$(node_file box)"
check "writes Port" grep -qx '  Port 2222' "$(node_file box)"
check "runs ssh-copy-id on the alias" logged "id_ed25519_fleet.pub box"

new_case "add takes a Tailscale name and the master's user by default"
fleet add heavy heavy.tail1234.ts.net
check "exits 0" ok
check "writes the name" grep -qx '  HostName heavy.tail1234.ts.net' "$(node_file heavy)"
check "uses \$USER" grep -qx '  User tester' "$(node_file heavy)"

for bad in "box 10.0.0.6 ProxyCommand evil" "box 10.0.0.6 --user a b" "box 10.0.0.6 --port 0" \
           "box 10.0.0.6 --port 70000" "box 10.0.0.6 --port x" "Bad_Name 10.0.0.6" "list 10.0.0.6" "box" \
           "box 10.0.0.6 --user" "box 10.0.0.6 --colour red"; do
  new_case "add rejects: $bad"
  # shellcheck disable=SC2086 # each case is a list of words on purpose
  fleet add $bad
  check "fails" failed
  check "writes nothing" not exists "$(node_file box)"
  check "does not try the key" not logged "ssh-copy-id"
done

new_case "add rejects a value that would inject an SSH option"
fleet add box "10.0.0.6 ProxyCommand evil"
check "fails" failed
check "says the address is invalid" says "invalid address"

new_case "add undoes the node when the key cannot be installed"
fleet FAKE_COPY_RC=1 add box 10.0.0.5
check "fails" failed
check "removes the node file" not exists "$(node_file box)"
check "says it was not registered" says "was not registered"
fleet add box 10.0.0.5
check "a retry works without remove" ok

new_case "add refuses an existing name"
fleet add box 10.0.0.5
fleet add box 10.0.0.9
check "fails" failed
check "keeps the first address" grep -qx '  HostName 10.0.0.5' "$(node_file box)"

new_case "edit changes the address and keeps the rest"
fleet add box 10.0.0.5 --user me --port 2222
: > "$LOG"
fleet edit box --address box.tail1234.ts.net
check "exits 0" ok
check "writes the new address" grep -qx '  HostName box.tail1234.ts.net' "$(node_file box)"
check "keeps the user" grep -qx '  User me' "$(node_file box)"
check "keeps the port" grep -qx '  Port 2222' "$(node_file box)"
check "does not install the key again" not logged "ssh-copy-id"
fleet edit box --user other --port 22
check "changes user and port" grep -qx '  User other' "$(node_file box)"
check "changes the port" grep -qx '  Port 22' "$(node_file box)"

for bad in "box --address 10.0.0.6@x" "box --port 0" "box --user" "box" "box --colour red" "nobody --address 10.0.0.6"; do
  new_case "edit rejects: $bad"
  fleet add box 10.0.0.5
  # shellcheck disable=SC2086 # each case is a list of words on purpose
  fleet edit $bad
  check "fails" failed
  check "keeps the old address" grep -qx '  HostName 10.0.0.5' "$(node_file box)"
done

new_case "add points an existing name to edit"
fleet add box 10.0.0.5
fleet add box 10.0.0.9
check "mentions fleet edit" says "fleet edit box"

new_case "list and remove"
fleet add one 10.0.0.1
fleet add two two.tail1234.ts.net --user me
fleet list
check "lists both" says "two              me         two.tail1234.ts.net"
fleet remove one
check "remove exits 0" ok
check "remove deletes the file" not exists "$(node_file one)"
fleet one sessions
check "a removed node is unknown" says "unknown node 'one'"

new_case "messages follow FLEET_LANG"
fleet FLEET_LANG=es nobody sessions
check "Spanish when asked" says "no conozco el nodo 'nobody'"
fleet FLEET_LANG=en nobody sessions
check "English when asked" says "unknown node 'nobody'"

new_case "version"
fleet --version
check "--version prints it" says "fleet 0."
fleet version
check "version prints it too" says "fleet 0."

new_case "help lists every action"
fleet help
check "exits 0" ok
for word in "fleet add" "fleet edit" "fleet remove" "fleet doctor" "fleet upgrade" "fleet uninstall" " open " " claude " " sessions" " close " " tunnel " " login " \
            " screen" " check"; do
  check "mentions$word" says "$word"
done

# --- tunnel, login, screen --------------------------------------------------------------------------------------

new_case "tunnel forwards each port to the node's localhost"
fleet add box 10.0.0.5
fleet box tunnel 3000 8080
check "exits 0" ok
check "forwards 3000" logged "-L 3000:localhost:3000"
check "forwards 8080" logged "-L 8080:localhost:8080"
fleet box tunnel 3000 abc
check "rejects a port that is not a number" failed

new_case "stopping tunnel stops its ssh"
fleet add box 10.0.0.5
# The fake ssh stays up like a real tunnel; killing fleet has to take it down too, not leave it holding the port.
env HOME="$CASE_DIR/home" PATH="$STUBS:$PATH" LOG="$LOG" FAKE_SSH_HOLD=1 FLEET_LANG=en \
  "$FLEET_BASH" "$FLEET" box tunnel 3000 >/dev/null 2>&1 </dev/null &
TUNNEL_PID=$!
for _ in 1 2 3 4 5 6 7 8 9 10; do [[ -s "$CASE_DIR/ssh.pid" ]] && break; sleep 0.2; done
SSH_PID="$(cat "$CASE_DIR/ssh.pid" 2>/dev/null)"
kill "$TUNNEL_PID" 2>/dev/null; wait "$TUNNEL_PID" 2>/dev/null; sleep 0.3
check "the fake ssh started" test -n "$SSH_PID"
check "no ssh is left running" not kill -0 "${SSH_PID:-0}" 2>/dev/null
[[ -n "$SSH_PID" ]] && kill "$SSH_PID" 2>/dev/null

new_case "login tunnels a localhost redirect, then opens it"
fleet add box 10.0.0.5
url='https://accounts.example.com/auth?redirect_uri=http%3A%2F%2Flocalhost%3A8085%2F&state=x'
fleet box login "$url"
check "exits 0" ok
check "tunnels the redirect port" logged "-L 8085:localhost:8085"
check "opens the URL" logged "open $url"

new_case "login opens a code-paste login without a tunnel"
fleet add box 10.0.0.5
url='https://accounts.example.com/auth?redirect_uri=https%3A%2F%2Fsdk.cloud.google.com%2Fauthcode.html'
fleet box login "$url"
check "exits 0" ok
check "opens no tunnel" not logged " -L "
check "opens the URL" logged "open $url"
check "tells to paste the code" says "paste the code"

new_case "screen opens the node's VNC address"
fleet add box 10.0.0.5
fleet box screen
check "opens vnc://" logged "open vnc://10.0.0.5"

# --- check ------------------------------------------------------------------------------------------------------

new_case "check proves the key on a fresh connection"
fleet add box 10.0.0.5
fleet box check
check "exits 0" ok
check "reports the node" says "box"
check "uses BatchMode" logged "BatchMode=yes"
check "does not reuse an open connection" logged "ControlPath=none"

new_case "check reports a node it cannot reach"
fleet add box 10.0.0.5
fleet FAKE_SSH_FAIL=1 box check
check "fails" failed
check "says so" says "could not reach 'box'"

# --- install and uninstall --------------------------------------------------------------------------------------

new_case "uninstall undoes install and keeps nodes and key"
printf 'Host other\n  HostName 10.9.9.9\n' > "$CASE_DIR/home/.ssh/config"
OUT="$(HOME="$CASE_DIR/home" "$FLEET_BASH" "$ROOT/install.sh" 2>&1)"; RC=$?
check "install exits 0" ok
check "install links fleet" test -L "$CASE_DIR/home/.local/bin/fleet"
check "install adds the Include" grep -qxF "Include config.d/fleet-*" "$CASE_DIR/home/.ssh/config"
fleet add box 10.0.0.5
OUT="$(HOME="$CASE_DIR/home" FLEET_LANG=en "$FLEET_BASH" "$ROOT/uninstall.sh" 2>&1)"; RC=$?
check "uninstall exits 0" ok
check "removes the link" not test -e "$CASE_DIR/home/.local/bin/fleet"
check "removes the Include" not grep -qxF "Include config.d/fleet-*" "$CASE_DIR/home/.ssh/config"
check "keeps the rest of the config" grep -qx '  HostName 10.9.9.9' "$CASE_DIR/home/.ssh/config"
check "keeps the node file" exists "$(node_file box)"
check "keeps the key" exists "$CASE_DIR/home/.ssh/id_ed25519_fleet"
check "says what it kept" says "1 node file(s)"
OUT="$(HOME="$CASE_DIR/home" FLEET_LANG=en "$FLEET_BASH" "$ROOT/uninstall.sh" 2>&1)"; RC=$?
check "a second run is safe" ok

new_case "uninstall keeps a fleet that is not the one running"
mkdir -p "$CASE_DIR/home/.local/bin"
ln -s /usr/bin/true "$CASE_DIR/home/.local/bin/fleet"
OUT="$(HOME="$CASE_DIR/home" FLEET_LANG=en "$FLEET_BASH" "$ROOT/uninstall.sh" 2>&1)"; RC=$?
check "exits 0" ok
check "keeps the other link" test -L "$CASE_DIR/home/.local/bin/fleet"
check "says why" says "it is not this fleet"

# --- install without a clone ------------------------------------------------------------------------------------

BIN="home/.local/bin/fleet"

new_case "the piped installer copies the released fleet"
make_release 0.0.1
install_piped
check "exits 0" ok
check "installs a file, not a link" test -f "$CASE_DIR/$BIN" -a ! -L "$CASE_DIR/$BIN"
check "makes it executable" test -x "$CASE_DIR/$BIN"
check "adds the Include" grep -qxF "Include config.d/fleet-*" "$CASE_DIR/home/.ssh/config"
check "leaves nothing half-written" not test -e "$CASE_DIR/$BIN.new"
installed_fleet --version
check "the copy runs" says "fleet 0.0.1"
install_piped
check "a second run is safe" ok

new_case "the installer refuses a download that does not match its checksum"
make_release 0.0.1
echo "# tampered" >> "$RELEASE/fleet"
install_piped
check "fails" failed
check "says so" says "does not match its checksum"
check "installs nothing" not test -e "$CASE_DIR/$BIN"

new_case "the installer fails when the release is not there"
RELEASE="$CASE_DIR/no-such-release"
install_piped
check "fails" failed
check "installs nothing" not test -e "$CASE_DIR/$BIN"

new_case "the installer keeps a file that is not fleet"
make_release 0.0.1
mkdir -p "$CASE_DIR/home/.local/bin"
echo "not fleet" > "$CASE_DIR/$BIN"
install_piped
check "fails" failed
check "keeps the file" grep -qx "not fleet" "$CASE_DIR/$BIN"

new_case "the installer replaces the link an install from a clone left"
make_release 0.0.1
mkdir -p "$CASE_DIR/home/.local/bin" "$CASE_DIR/clone/bin"
cp "$ROOT/bin/fleet" "$CASE_DIR/clone/bin/fleet"
ln -s "$CASE_DIR/clone/bin/fleet" "$CASE_DIR/$BIN"
install_piped
check "exits 0" ok
check "installs a file, not a link" test -f "$CASE_DIR/$BIN" -a ! -L "$CASE_DIR/$BIN"
check "leaves the clone's fleet untouched" cmp -s "$ROOT/bin/fleet" "$CASE_DIR/clone/bin/fleet"
check "says what it replaced" says "replaced  the link to $CASE_DIR/clone/bin/fleet"
installed_fleet --version
check "the copy is the release" says "fleet 0.0.1"

new_case "the installer replaces a link whose clone is gone"
make_release 0.0.1
mkdir -p "$CASE_DIR/home/.local/bin"
ln -s "$CASE_DIR/no-such-clone/bin/fleet" "$CASE_DIR/$BIN"
install_piped
check "exits 0" ok
check "installs a file, not a link" test -f "$CASE_DIR/$BIN" -a ! -L "$CASE_DIR/$BIN"

new_case "the installer keeps a link to something that is not fleet"
make_release 0.0.1
mkdir -p "$CASE_DIR/home/.local/bin"
echo "not fleet" > "$CASE_DIR/other"
ln -s "$CASE_DIR/other" "$CASE_DIR/$BIN"
install_piped
check "fails" failed
check "keeps the link" test -L "$CASE_DIR/$BIN"
check "keeps what it points to" grep -qx "not fleet" "$CASE_DIR/other"
check "says how to remove it" says "rm $CASE_DIR/$BIN"

new_case "FLEET_VERSION picks that release"
# The fake curl only records the URL: the case is about which one the installer asks for.
mkdir -p "$CASE_DIR/fakebin"
printf '#!/usr/bin/env bash\necho "curl $*" >> "$LOG"\nexit 22\n' > "$CASE_DIR/fakebin/curl"
chmod +x "$CASE_DIR/fakebin/curl"
OUT="$(env HOME="$CASE_DIR/home" PATH="$CASE_DIR/fakebin:$PATH" LOG="$LOG" FLEET_VERSION=1.2.3 \
  "$FLEET_BASH" < "$ROOT/install.sh" 2>&1)"; RC=$?
check "asks for the pinned release" logged "releases/download/v1.2.3/fleet"
OUT="$(env HOME="$CASE_DIR/home" PATH="$CASE_DIR/fakebin:$PATH" LOG="$LOG" "$FLEET_BASH" < "$ROOT/install.sh" 2>&1)"; RC=$?
check "asks for the latest one otherwise" logged "releases/latest/download/fleet"

new_case "upgrade replaces the installed copy with the latest release"
make_release 0.0.1
install_piped
make_release 0.0.2
installed_fleet upgrade
check "exits 0" ok
installed_fleet --version
check "runs the new version" says "fleet 0.0.2"

new_case "a failed upgrade leaves the installed copy"
make_release 0.0.1
install_piped
make_release 0.0.2
echo "# tampered" >> "$RELEASE/fleet"
installed_fleet upgrade
check "fails" failed
check "says which version is still there" says "fleet 0.0.1 is still installed"
installed_fleet --version
check "the old version still runs" says "fleet 0.0.1"

new_case "upgrade from a clone points to git pull"
make_release 0.0.2
fleet FLEET_RELEASE_URL="file://$RELEASE" upgrade
check "fails" failed
check "says how" says "git pull"
check "installs nothing" not test -e "$CASE_DIR/$BIN"

new_case "uninstall removes an installed copy and keeps nodes and key"
make_release 0.0.1
install_piped
fleet add box 10.0.0.5
installed_fleet uninstall
check "exits 0" ok
check "removes the copy" not test -e "$CASE_DIR/$BIN"
check "removes the Include" not grep -qxF "Include config.d/fleet-*" "$CASE_DIR/home/.ssh/config"
check "keeps the node file" exists "$(node_file box)"
check "says what it kept" says "1 node file(s)"

new_case "upgrade and uninstall cannot be node names"
for name in upgrade uninstall; do
  fleet add "$name" 10.0.0.5
  check "$name is refused" failed
  check "$name writes nothing" not exists "$(node_file "$name")"
done

# --- sessions on a real tmux ------------------------------------------------------------------------------------

if command -v tmux >/dev/null 2>&1; then
  new_case "close kills only the session with that exact name"
  fleet add box 10.0.0.5
  tmux_here new -d -s roax
  tmux_here new -d -s other
  fleet FAKE_SSH_EXEC=1 box close ro
  check "a name prefix fails" failed
  check "roax survives" has_session roax
  fleet FAKE_SSH_EXEC=1 box close roax
  check "the exact name works" ok
  check "roax is gone" not has_session roax
  check "other is untouched" has_session other
  fleet FAKE_SSH_EXEC=1 box sessions
  check "sessions lists what is left" says "other:"
  tmux_here kill-server 2>/dev/null || true

  new_case "open refuses a missing folder for a new session"
  fleet add box 10.0.0.5
  fleet FAKE_SSH_EXEC=1 box open fresh no/such/dir
  check "fails" failed
  check "names the folder" says "No such directory on the node: no/such/dir"
  check "creates no session" not has_session fresh
  tmux_here new -d -s kept
  fleet FAKE_SSH_EXEC=1 box open kept no/such/dir
  check "an existing session is still resumed" not says "No such directory"
  tmux_here kill-server 2>/dev/null || true
else
  CASE="tmux"; skip "tmux is not installed"
fi

echo
echo "$PASS passed, $FAIL failed, $SKIP skipped ($("$FLEET_BASH" -c 'echo "bash $BASH_VERSION"'))"
[[ "$FAIL" -eq 0 ]]
