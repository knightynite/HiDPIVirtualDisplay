#!/bin/bash
# A second copy of the app closes itself. It shows a message when the first copy runs from
# another file, which is the case after an update in the Finder. This runs the function that
# decides it against real processes. The app itself does not start.
set -euo pipefail
cd "$(dirname "$0")/.."
SOURCE=${APP_SOURCE:-Sources/HiDPIDisplayApp.swift}
tmp=$(mktemp -d)
first=
trap 'kill $first 2>/dev/null || true; rm -rf "$tmp"' EXIT

{
    echo 'import Foundation'
    awk '/func runsFromAnotherFile\(/{p=1; sub(/private /, "")} p{print} p && /^    }$/{exit}' "$SOURCE"
    cat <<'SWIFT'
if CommandLine.arguments.count < 2 { sleep(60); exit(0) }
print(runsFromAnotherFile(pid_t(CommandLine.arguments[1])!) ? "message" : "silent")
SWIFT
} > "$tmp/main.swift"
swiftc -o "$tmp/program" "$tmp/main.swift"

failures=0; checks=0
start() { rm -rf "$tmp/Applications" "$tmp/Trash"; mkdir -p "$tmp/Applications" "$tmp/Trash"
          cp "$tmp/program" "$tmp/Applications/app"; "$tmp/Applications/app" & first=$!; sleep 0.2; }
check() { # name, expected answer, program that asks
    local got; got=$("$3" "$first"); checks=$((checks+1))
    [ "$got" = "$2" ] || { failures=$((failures+1)); echo "FAIL $1: $got, expected $2"; }
}
finish() { kill "$first"; wait "$first" 2>/dev/null || true; }

start
check "the same app opened two times" silent "$tmp/Applications/app"
check "a copy from another folder, for example the disk image" message "$tmp/program"
mv "$tmp/Applications/app" "$tmp/Trash/app"; cp "$tmp/program" "$tmp/Applications/app"
check "update in the Finder, the old version is in the Trash" message "$tmp/Applications/app"
rm "$tmp/Trash/app"
check "the same, and the Trash is empty" message "$tmp/Applications/app"
finish
check "the first copy ended in the meantime" silent "$tmp/Applications/app"
# A limit: for a file that was deleted, macOS gives the old path, and the new version is there.
start
rm "$tmp/Applications/app"; cp "$tmp/program" "$tmp/Applications/app"
check "update with Homebrew, the new version is at the path of the deleted one" silent "$tmp/Applications/app"
finish

echo "$failures failures in $checks checks"
[ "$failures" = 0 ]
