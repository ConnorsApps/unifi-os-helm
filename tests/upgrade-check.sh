#!/usr/bin/env bash
# Offline test of `scripts/upgrade.sh check` on saved fw-update + releases-RSS fixtures, run in a
# scratch tree so the real uos-version.env and check.json are never touched.
#
# Usage: tests/upgrade-check.sh        (make upgrade-check-test; part of make test)
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
FW="$ROOT/scripts/testdata/fw-update.sample.json"     # installers: 5.1.42
RSS="$ROOT/scripts/testdata/releases-rss.sample.xml"  # 6.0.24, 5.1.42, and Beta/rc 7.0.1 titles that must be ignored

tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
mkdir "$tmp/scripts"
cp "$ROOT/scripts/upgrade.sh" "$ROOT/scripts/uos-latest.sh" "$tmp/scripts/"

sed 's/5\.1\.42/6.0.24/g' "$FW" > "$tmp/fw-6.0.24.json"
sed -e 's/6\.0\.24/5.1.9/g' -e 's/5\.1\.42/5.1.8/g' "$RSS" > "$tmp/rss-older.xml"  # 5.1.9 > 5.1.42 as a string
tr -d '\n' < "$RSS" > "$tmp/rss-oneline.xml"                                       # minified feed
sed 's/$/\r/' "$RSS" > "$tmp/rss-crlf.xml"
sed '/<item>/d' "$RSS" > "$tmp/rss-no-items.xml"

check() { # <pin> <fw-file> [check args...]: run `check` in the scratch tree, print check.json compact
  printf 'UOS_VERSION=%s\n' "$1" > "$tmp/uos-version.env"
  local fw="$2"; shift 2
  rm -rf "$tmp/file-dumps"
  (cd "$tmp" && env -u UOS_VERSION_FILE scripts/upgrade.sh check --from-file "$fw" "$@") > /dev/null 2> "$tmp/err" || return 1
  jq -c . "$tmp/file-dumps/upgrade/check.json"
}
want() { # <update> <from> <to> [pending]
  jq -nc --argjson u "$1" --arg f "$2" --arg t "$3" --arg p "${4:-}" \
    '{update: $u, from: $f, to: $t, title: "Upgrade to unifi-os \($t)"} + (if $p != "" then {pending: $p} else {} end)'
}

failed=0 total=0
t() { # <name> <want-json> <pin> <fw-file> [check args...]
  local name="$1" expected="$2" got=""; shift 2
  total=$((total + 1))
  if got="$(check "$@")" && [ "$got" = "$expected" ]; then echo "ok   $name"; return 0; fi
  echo "FAIL $name: got '$got' $(tr '\n' ' ' < "$tmp/err"), want $expected"
  failed=$((failed + 1))
}

#   name                         want                                      pin    fw                   args
t "announced > both: pending"    "$(want false 5.1.42 5.1.42 6.0.24)"      5.1.42 "$FW"                --rss-from-file "$RSS"
t "announced == to: none"        "$(want true  5.1.42 6.0.24)"             5.1.42 "$tmp/fw-6.0.24.json" --rss-from-file "$RSS"
t "announced < to: none"         "$(want false 5.1.42 5.1.42)"             5.1.42 "$FW"                --rss-from-file "$tmp/rss-older.xml"
t "one-line feed: newest wins"   "$(want false 5.1.42 5.1.42 6.0.24)"      5.1.42 "$FW"                --rss-from-file "$tmp/rss-oneline.xml"
t "CRLF feed"                    "$(want false 5.1.42 5.1.42 6.0.24)"      5.1.42 "$FW"                --rss-from-file "$tmp/rss-crlf.xml"
t "no versions in feed"          "$(want false 5.1.42 5.1.42)"             5.1.42 "$FW"                --rss-from-file "$tmp/rss-no-items.xml"
UOS_RELEASES_RSS_URL=http://127.0.0.1:1/rss \
t "RSS unreachable"               "$(want false 5.1.42 5.1.42)"             5.1.42 "$FW"

echo "$((total - failed))/$total passed"
[ "$failed" -eq 0 ]
