#!/bin/bash
# After a preset change the app ends, and a small shell script opens it again if macOS does not.
# This runs that script from the source with a stand-in for the app and `touch` in place of `open`.
set -euo pipefail
cd "$(dirname "$0")/.."
SOURCE=${APP_SOURCE:-Sources/HiDPIDisplayApp.swift}
tmp=$(mktemp -d)
trap 'pkill -x "$name" 2>/dev/null || true; rm -rf "$tmp"' EXIT
name=g9rh$$                 # pgrep -x compares the whole name

script=$(sed -n 's/^ *task\.arguments = \["-c", "\(.*\)", bundlePath, .*/\1/p' "$SOURCE" | sed 's/\\"/"/g')
[ -n "$script" ] || { echo "No restart script in $SOURCE"; exit 1; }
for text in '/usr/bin/pgrep -U "$2" -x HiDPIDisplay ' '/usr/bin/open "$0"'; do
    [ "$(grep -oF -- "$text" <<< "$script" | wc -l)" -eq 1 ] || { echo "The restart script has another form: $text"; exit 1; }
done
printf 'int sleep(int); int main(int c, char **v) { sleep(c > 1 ? 1 : 60); return 0; }' > "$tmp/app.c"

run() { # number, text, expected answer, seconds until the new copy is there or -, seconds until it is quit or -, name of the app
    local n=$1 what=$2 want=$3 comes=$4 quits=$5 got=closed old new="" p="${6:-$name-$1}"
    local bundle="$tmp/$n/My \$(touch x) \"App\".app"
    mkdir -p "$bundle"; cc -w -o "$tmp/$n/$p" "$tmp/app.c"; cc -w -o "$tmp/$n/old" "$tmp/app.c"
    local text=${script/ -x HiDPIDisplay / -x $p }; text=${text/\/usr\/bin\/open \"\$0\"//usr/bin/touch \"\$0/opened\"}
    "$tmp/$n/old" 1 & old=$!                    # the old copy needs a second to end
    /bin/sh -c "$text" "$bundle" "$old" "$(id -u)" & local helper=$!
    wait "$old" || true
    if [ "$comes" != - ]; then sleep "$comes"; "$tmp/$n/$p" & new=$!; fi
    if [ "$quits" != - ]; then sleep "$quits"; kill "$new"; wait "$new" 2>/dev/null || true; fi
    wait "$helper" || true
    [ -e "$bundle/opened" ] && got=opened
    [ -z "$new" ] || kill "$new" 2>/dev/null || true
    if [ "$got" = "$want" ]; then echo "ok $what" > "$tmp/$n.txt"; else echo "FAIL $what: $got, expected $want" > "$tmp/$n.txt"; fi
}
run 1 "nothing comes back: the script opens the app" opened - - &
run 2 "the app is back after 2 s" closed 2 - &
run 3 "the app is back after 4 s" closed 4 - &
run 4 "back after 1 s, and the user quits it 1 s later" closed 1 1 &
run 5 "back after 2 s, and the user quits it 1.5 s later" closed 2 1.5 &
run 6 "back at once, and the user quits it 3 s later" closed 0 3 &
# Another user has the app open. The stand-in is powerd, a process of macOS with another user.
[ -n "$(pgrep -x powerd)" ] && [ -z "$(pgrep -U "$(id -u)" -x powerd)" ] || { echo "powerd is no process of another user"; exit 1; }
run 7 "only another user has the app open: the script opens the app" opened - - powerd &
wait
cat "$tmp"/[1-7].txt | grep FAIL || true
failures=$(cat "$tmp"/[1-7].txt | grep -c FAIL || true)
[ "$(cat "$tmp"/[1-7].txt | wc -l)" -eq 7 ] || { echo "a case did not end"; exit 1; }
[ ! -e x ] || { echo "FAIL the path ran as a command"; exit 1; }
echo "$failures failures in 7 checks"
[ "$failures" = 0 ]
