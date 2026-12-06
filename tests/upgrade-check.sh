#!/usr/bin/env bash
# Offline test of `scripts/upgrade.sh check`: saved fw-update + releases-RSS
# responses, run from a scratch copy of the scripts so the real uos-version.env
# and file-dumps/upgrade/check.json are never touched or read.
#
# Usage: tests/upgrade-check.sh        (make upgrade-check-test; part of make test)
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
FW="$ROOT/scripts/testdata/fw-update.sample.json"       # installers: 5.1.42 only
RSS="$ROOT/scripts/testdata/releases-rss.sample.xml"    # announces 6.0.24 and 5.1.42

tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
mkdir "$tmp/scripts"
cp "$ROOT/scripts/upgrade.sh" "$ROOT/scripts/uos-latest.sh" "$tmp/scripts/"

# Variants derived from the fixtures. 5.1.9 sorts above 5.1.42 as a string, not as a version.
sed 's/5\.1\.42/6.0.24/g' "$FW" > "$tmp/fw-6.0.24.json"
sed -e 's/6\.0\.24/5.1.9/g' -e 's/5\.1\.42/5.1.8/g' "$RSS" > "$tmp/rss-older.xml"
sed '/<item>/,/<\/item>/d' "$RSS" > "$tmp/rss-channel-only.xml"
: > "$tmp/rss-empty.xml"
tr -d '\n' < "$RSS" > "$tmp/rss-oneline.xml"                  # a minified feed: every item on one line
sed 's/$/\r/' "$RSS" > "$tmp/rss-crlf.xml"
# Pre-release and suffixed titles are not releases: 7.0.1 must not be announced, so the answer stays 6.0.24.
sed 's#<title><!\[CDATA\[UniFi OS Server 6\.0\.24\]\]></title>#&<title><![CDATA[UniFi OS Server 7.0.1 (Beta)]]></title><title><![CDATA[UniFi OS Server 7.0.1-rc1]]></title>#' "$RSS" > "$tmp/rss-beta.xml"
grep -q '7\.0\.1 (Beta)' "$tmp/rss-beta.xml" # the fixture edit took

# `check` with the given pin in the scratch tree; prints check.json compact. stderr -> $tmp/err
run() { # <pin> <fw-file> [check args...]
  printf 'UOS_VERSION=%s\n' "$1" > "$tmp/uos-version.env"
  local fw="$2"; shift 2
  rm -rf "$tmp/file-dumps"
  (cd "$tmp" && env -u UOS_VERSION_FILE scripts/upgrade.sh check --from-file "$fw" "$@") > "$tmp/out" 2> "$tmp/err"
  jq -c . "$tmp/file-dumps/upgrade/check.json"
}
want() { # <update> <from> <to> [pending]
  jq -nc --argjson u "$1" --arg f "$2" --arg t "$3" --arg p "${4:-}" \
    '{update: $u, from: $f, to: $t, title: "Upgrade to unifi-os \($t)"} + (if $p != "" then {pending: $p} else {} end)'
}

failed=0 total=0
t() { # <name> <warn: yes|no> <want-json> <pin> <fw-file> [check args...]
  local name="$1" warn="$2" expected="$3" got="" rc=0 warned=no; shift 3
  total=$((total + 1))
  got="$(run "$@")" || rc=$?
  grep -q '^WARN: .*RSS' "$tmp/err" && warned=yes
  if [ "$rc" -ne 0 ]; then
    echo "FAIL $name: check exited $rc: $(tr '\n' ' ' < "$tmp/err")"
  elif [ "$got" != "$expected" ]; then
    echo "FAIL $name: got $got, want $expected"
  elif [ "$warned" != "$warn" ]; then
    echo "FAIL $name: RSS warning: got $warned, want $warn"
  else
    echo "ok   $name"
    return 0
  fi
  failed=$((failed + 1))
}

#   name                                  warn  want                              pin     fw                  args
t "announced newer than both: pending"   no  "$(want false 5.1.42 5.1.42 6.0.24)" 5.1.42 "$FW"              --rss-from-file "$RSS"
t "update available and pending"         no  "$(want true  5.1.40 5.1.42 6.0.24)" 5.1.40 "$FW"              --rss-from-file "$RSS"
t "announced == installable: none"       no  "$(want true  5.1.42 6.0.24)"         5.1.42 "$tmp/fw-6.0.24.json" --rss-from-file "$RSS"
t "announced older (5.1.9 < 5.1.42)"     no  "$(want false 5.1.42 5.1.42)"         5.1.42 "$FW"              --rss-from-file "$tmp/rss-older.xml"
t "one-line feed: still the newest"       no  "$(want false 5.1.42 5.1.42 6.0.24)" 5.1.42 "$FW"              --rss-from-file "$tmp/rss-oneline.xml"
t "CRLF line endings"                    no  "$(want false 5.1.42 5.1.42 6.0.24)" 5.1.42 "$FW"              --rss-from-file "$tmp/rss-crlf.xml"
t "Beta and rc titles are not releases"  no  "$(want false 5.1.42 5.1.42 6.0.24)" 5.1.42 "$FW"              --rss-from-file "$tmp/rss-beta.xml"
t "RSS with only a channel title"        yes "$(want false 5.1.42 5.1.42)"         5.1.42 "$FW"              --rss-from-file "$tmp/rss-channel-only.xml"
t "RSS file empty"                       yes "$(want false 5.1.42 5.1.42)"         5.1.42 "$FW"              --rss-from-file "$tmp/rss-empty.xml"
t "RSS file missing"                     yes "$(want false 5.1.42 5.1.42)"         5.1.42 "$FW"              --rss-from-file "$tmp/nope.xml"
UOS_RELEASES_RSS_URL=http://127.0.0.1:1/rss \
t "RSS unreachable"                      yes "$(want false 5.1.42 5.1.42)"         5.1.42 "$FW"

# uos-latest.sh --check keeps its exit codes (0 / 10) and gains the announced= line.
latest() { # <pin> -> rc and output in $rc / $latest_out
  printf 'UOS_VERSION=%s\n' "$1" > "$tmp/uos-version.env"
  rc=0
  latest_out="$(cd "$tmp" && env -u UOS_VERSION_FILE scripts/uos-latest.sh --check --from-file "$FW" --rss-from-file "$RSS" 2>/dev/null)" || rc=$?
}
for case in "5.1.42 0 false" "5.1.40 10 true"; do
  read -r pin want_rc want_update <<<"$case"
  total=$((total + 1)); latest "$pin"
  if [ "$rc" -eq "$want_rc" ] && grep -qx "update_available=$want_update" <<<"$latest_out" && grep -qx 'announced=6.0.24' <<<"$latest_out"; then
    echo "ok   uos-latest --check at $pin: exit $rc, announced=6.0.24"
  else
    echo "FAIL uos-latest --check at $pin: exit $rc (want $want_rc): $latest_out"; failed=$((failed + 1))
  fi
done

echo "$((total - failed))/$total passed"
[ "$failed" -eq 0 ]
