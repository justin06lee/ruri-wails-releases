#!/usr/bin/env bash
# What a Linux user gets from a release, on real Linux: the tar.gz checked
# against its checksum and unpacked, ruri started on a screen, its window
# and its agent seen to come up, a phone's pairing done against its door, a
# prompt answered by the agent CLI itself, an update put in place while it
# runs, and the updated ruri started again. Screenshots and logs go to the
# out folder.
#
#   scripts/smoke.sh <tar.gz> <checksums.txt> <out-dir> [<next tar.gz> <next version>]
#
# It wants a display (DISPLAY, with a window manager on it for the close),
# and curl, jq, xdotool, wmctrl and scrot.
set -u
TARBALL=$1; SUMS=$2; OUT=$3; NEXT=${4:-}; NEXT_VERSION=${5:-}
fails=()
check() { if [ "$1" = 0 ]; then echo "  ok    $2"; else echo "  FAIL  $2"; fails+=("$2"); fi; }
ok() { "$@" >/dev/null 2>&1; echo $?; }
shot() { scrot -o "$OUT/$1" >/dev/null 2>&1 && echo "screenshot $1" || echo "no screenshot $1"; }
mkdir -p "$OUT"
TMP=${RUNNER_TEMP:-/tmp}

echo "== the download"
name=$(basename "$TARBALL")
want=$(awk -v n="$name" '$2 == n { print $1 }' "$SUMS")
got=$(sha256sum "$TARBALL" | cut -d' ' -f1)
check "$([ -n "$want" ] && [ "$want" = "$got" ]; echo $?)" "the tar.gz matches checksums.txt ($got)"
app="$TMP/ruri-app"; rm -rf "$app"; mkdir -p "$app"
tar -xzf "$TARBALL" -C "$app"
dir="$app/ruri-wails"; exe="$dir/ruri"
check "$(ok test -x "$exe")" "the tar.gz holds ruri-wails/ruri"
check "$(ok test -x "$dir/ruri-agent")" "and ruri-wails/ruri-agent beside it"
missing=$(ldd "$exe" 2>/dev/null | grep "not found" | awk '{print $1}' | tr '\n' ' ')
check "$([ -z "$missing" ]; echo $?)" "every library ruri needs is on this system ${missing:+(missing: $missing)}"
version=$("$exe" --version 2>/dev/null)
echo "ruri --version: $version"
check "$([[ "$version" =~ ^v[0-9]+\.[0-9]+\.[0-9]+$ ]]; echo $?)" "ruri says its version"

echo "== a home of its own"
home2="$TMP/ruri-home"; rm -rf "$home2"; mkdir -p "$home2"
export HOME="$home2"
unset XDG_DATA_HOME XDG_CONFIG_HOME
export RURI_WAILS_PAIR_FILE="$home2/pair-link.txt" RURI_WAILS_DOOR_LOG=1
feed=""
if [ -n "$NEXT" ]; then
  # a stand-in for the releases feed, on this machine
  feedDir="$TMP/ruri-feed"; rm -rf "$feedDir"; mkdir -p "$feedDir"
  cp "$NEXT" "$feedDir/$name"
  (cd "$feedDir" && sha256sum "$name" > checksums.txt)
  jq -n --arg v "$NEXT_VERSION" --arg n "$name" '{tag_name: $v, assets: [
    {name: $n, browser_download_url: ("http://127.0.0.1:8765/" + $n)},
    {name: "checksums.txt", browser_download_url: "http://127.0.0.1:8765/checksums.txt"}]}' > "$feedDir/latest.json"
  python3 -m http.server 8765 --bind 127.0.0.1 --directory "$feedDir" >/dev/null 2>&1 &
  feed=$!
  export RURI_WAILS_RELEASES_URL=http://127.0.0.1:8765/latest.json
fi

# start: ruri on the screen, its pid in $pid; up: it stayed and has a window
start() {
  "$exe" >"$OUT/$1.out" 2>&1 &
  pid=$!
  echo "started pid $pid"
  alive=0
  for i in $(seq 1 15); do
    sleep 2
    if ! kill -0 "$pid" 2>/dev/null; then alive=1; echo "EXITED after $((i * 2))s"; tail -20 "$OUT/$1.out"; break; fi
  done
}
window() { xdotool search --onlyvisible --name '^ruri wails$' 2>/dev/null | head -1; }

echo "== the app"
start first
check "$alive" "ruri was still running after 30 seconds"
log="$home2/.config/ruri.wails/ruri.log"
if [ "$alive" = 0 ]; then
  win=$(window)
  check "$([ -n "$win" ]; echo $?)" "it has a window titled ruri wails"
  [ -n "$win" ] && echo "the window: $(xdotool getwindowgeometry "$win" | tr '\n' ' ') class $(xprop -id "$win" WM_CLASS 2>/dev/null | cut -d= -f2)"
  check "$(xprop -id "${win:-0}" WM_CLASS 2>/dev/null | grep -q '"ruri-wails"'; echo $?)" "the window goes by ruri-wails, as its launcher entry does"
  shot app-30s.png
  check "$(ok pgrep -f WebKitWebProcess)" "WebKit's page process is running"
  check "$(ok pgrep -P "$pid" -f ruri-agent)" "ruri-agent is running under it"
  entry="$home2/.local/share/applications/ruri-wails.desktop"
  check "$(grep -qsF "Exec=\"$exe\"" "$entry"; echo $?)" "it put itself in the launcher (ruri-wails.desktop names this ruri)"
  check "$(ok test -s "$home2/.local/share/icons/ruri-wails.png")" "with its icon"
  if command -v desktop-file-validate >/dev/null; then check "$(ok desktop-file-validate "$entry")" "and the entry is a valid one"; fi
fi

echo "== the door, as a phone"
if [ -s "$RURI_WAILS_PAIR_FILE" ]; then
  link=$(tr -d '\r\n' < "$RURI_WAILS_PAIR_FILE")
  port=$(printf %s "$link" | sed -nE 's/.*[?&]port=([0-9]+).*/\1/p')
  ticket=$(printf %s "$link" | sed -nE 's/.*[?&]ticket=([^&]+).*/\1/p')
  echo "the link: port $port"
  door="https://127.0.0.1:$port"
  hello=$(curl -sk "$door/remote/hello")
  check "$([ "$(jq -r .service <<<"$hello" 2>/dev/null)" = ruri ]; echo $?)" "the door answers its hello over TLS"
  answer=$(curl -sk -X POST "$door/pair/ticket" -H 'content-type: application/json' -d "$(jq -n --arg t "$ticket" '{ticket: $t, name: "smoke"}')")
  key=$(jq -r '.token // .key // empty' <<<"$answer" 2>/dev/null)
  check "$([ -n "$key" ]; echo $?)" "the ticket was taken for a key"
  status=$(curl -sk -H "x-ruri-token: $key" "$door/status?ids=1")
  check "$([ -n "$(jq -r '.computer // empty' <<<"$status" 2>/dev/null)" ]; echo $?)" "the status names this computer ($(jq -r .computer <<<"$status" 2>/dev/null))"
  echo "projects: $(jq '.projects | length' <<<"$status"); models offered: $(jq '.models | length' <<<"$status"); accounts: $(jq '.accounts | length' <<<"$status")"
  echo "harnesses among the models: $(jq -r '[.models[]?.harness] | unique | join(", ")' <<<"$status")"
  screens=$(curl -sk -H "x-ruri-token: $key" "$door/desk/screens")
  echo "screens: screen=$(jq -r .screen <<<"$screens") desks=$(jq '.desks | length' <<<"$screens")"
  check "$([ "$(jq -r .screen <<<"$screens" 2>/dev/null)" = true ]; echo $?)" "this computer's screen is offered"
  view=$(curl -sk -H "x-ruri-token: $key" "$door/desk/view")
  trouble=$(sed -nE 's/.*<p>([^<]*)<\/p>.*/\1/p' <<<"$view" | head -1)
  check "$(grep -q '<phaethon-desk ' <<<"$view"; echo $?)" "and its page carries the screen itself${trouble:+ (it said: $trouble)}"
  # a prompt, as a phone sends one, to the Home chat: nobody is signed in on
  # a runner, so what proves the agent CLI was found and started is its own
  # answer coming back ("Not logged in"), not a failure to start it
  sent=$(curl -sk -X POST "$door/chat/send" -H "x-ruri-token: $key" -H 'content-type: application/json' -d '{"id":"home","text":"Say hi in one word.","clientId":"smoke1"}')
  as=$(jq -r '.as // empty' <<<"$sent" 2>/dev/null)
  check "$([ -n "$as" ] && [ "$as" != failed ]; echo $?)" "a prompt was taken ($as)"
  said=""
  for i in $(seq 1 45); do
    sleep 2
    frame=$(curl -sk -H "x-ruri-token: $key" "$door/chat?id=home")
    [ "$(jq -r .state <<<"$frame" 2>/dev/null)" = working ] && continue
    said=$(jq -c '[.items[]? | select((.kind == "note" or .kind == "assistant") and (.pending | not) and .text != "")] | last // empty' <<<"$frame" 2>/dev/null)
    [ -n "$said" ] && break
  done
  if [ -n "$said" ]; then
    kind=$(jq -r .kind <<<"$said"); text=$(jq -r .text <<<"$said")
    echo "the chat answered ($kind): $text"
    check "$(grep -qiE 'ENOENT|EACCES|spawn|not installed|isn.t installed|cannot find|not found' <<<"$text"; [ $? != 0 ]; echo $?)" "the agent CLI was started (no failure to start it)"
    check "$([ "$kind" = assistant ] || grep -qiE 'log ?in|logged|sign|auth' <<<"$text"; echo $?)" "and what came back is its own answer (a reply, or its not signed in)"
  else
    echo "the chat: state $(jq -r .state <<<"$frame" 2>/dev/null), items $(jq '.items | length' <<<"$frame" 2>/dev/null)"
    check 1 "the chat answered a prompt within 90 seconds"
  fi
  refused=$(curl -sk -o /dev/null -w '%{http_code}' "$door/status")
  check "$([ "$refused" = 401 ]; echo $?)" "without a key the door answers 401 ($refused)"
else
  check 1 "the app left a pairing link (RURI_WAILS_PAIR_FILE)"
fi

updated=1
if [ -n "$NEXT" ] && [ "$alive" = 0 ]; then
  echo "== an update, while it runs"
  for i in $(seq 1 45); do
    [ -e "$dir/ruri.old" ] && { updated=0; break; }
    sleep 2
  done
  check "$updated" "the running ruri was set aside as ruri.old"
  if [ "$updated" = 0 ]; then
    sleep 3
    now=$("$exe" --version 2>/dev/null)
    check "$([ "$now" = "$NEXT_VERSION" ]; echo $?)" "the ruri in place says $now"
    check "$(ok test -e "$dir/ruri-agent.old")" "and its agent was replaced too"
    check "$(ok kill -0 "$pid")" "the old version kept running through it"
  fi
  shot app-updated.png
fi

quit() {
  wmctrl -c 'ruri wails' 2>/dev/null
  gone=1
  for i in $(seq 1 30); do kill -0 "$pid" 2>/dev/null || { gone=0; break; }; sleep 0.5; done
  check "$gone" "closing the window quits the app$1"
  [ "$gone" = 0 ] || kill -9 "$pid" 2>/dev/null
  sleep 2
  check "$(pgrep -f "$dir/ruri-agent" >/dev/null; [ $? != 0 ]; echo $?)" "and its agent went with it"
}
[ "$alive" = 0 ] && quit ""

if [ "$updated" = 0 ]; then
  echo "== the updated ruri, started again"
  start second
  check "$alive" "the new ruri was still running after 30 seconds"
  if [ "$alive" = 0 ]; then
    check "$([ -n "$(window)" ]; echo $?)" "it has its window"
    check "$(ls "$dir" | grep -q '\.old'; [ $? != 0 ]; echo $?)" "and it cleared away the version it replaced ($(ls "$dir" | tr '\n' ' '))"
    shot app-second.png
    quit " again"
  fi
fi

check "$(ok test -s "$log")" "the app wrote ruri.log"
if [ -s "$log" ]; then
  cp "$log" "$OUT/ruri.log"
  echo "--- ruri.log"; head -200 "$log"
  check "$(ok grep -q 'ruri-agent ready' "$log")" "the agent said it was ready"
  check "$(grep -qE 'panic|fatal error' "$log"; [ $? != 0 ]; echo $?)" "no panic in the log"
fi

[ -n "$feed" ] && kill "$feed" 2>/dev/null
pkill -f "$dir/ruri-agent" 2>/dev/null
if [ ${#fails[@]} -gt 0 ]; then
  printf '::error::smoke: %d failed: ' "${#fails[@]}"; (IFS=';'; echo "${fails[*]}")
  exit 1
fi
echo "smoke: all checks passed"
