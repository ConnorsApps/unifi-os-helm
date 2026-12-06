#!/usr/bin/env bash
# Report the latest UniFi OS Server release for Linux: version, release date,
# release notes, and per-architecture installer URLs + sha256 checksums.
#
# Sources (both unauthenticated JSON APIs, queried by ui.com itself):
#   1. fw-update firmware API (primary; has sha256 + size):
#        https://fw-update.ubnt.com/api/firmware-latest?filter=eq~~product~~unifi-os-server&filter=eq~~channel~~release
#   2. ui.com download catalogue (fallback; no checksums):
#        https://download.svc.ui.com/v1/software-downloads
#
# --check also reads the community releases RSS (best effort, awareness only):
# Ubiquiti announces a release there a day or two before its installers reach
# the fw-update feed. The newest announced version is printed as announced=
# (empty when the RSS is unreachable or unparseable; that never changes the
# exit code). UOS_RELEASES_RSS_URL overrides the feed URL.
#
# Usage:
#   scripts/uos-latest.sh                 # KEY=value lines, same keys as uos-version.env
#   scripts/uos-latest.sh --json          # normalized JSON
#   scripts/uos-latest.sh --check         # compare with uos-version.env; exit 10 if an update exists
#   scripts/uos-latest.sh --from-file f   # parse a saved response from either API (offline use)
#   scripts/uos-latest.sh --rss-from-file f   # with --check: read a saved releases RSS (offline use)
#   scripts/uos-latest.sh --source software-downloads
#
# Exit codes: 0 ok / up to date, 10 update available (--check), 1 error.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
VERSION_FILE="${UOS_VERSION_FILE:-$ROOT/uos-version.env}"

FW_UPDATE_URL='https://fw-update.ubnt.com/api/firmware-latest?filter=eq~~product~~unifi-os-server&filter=eq~~channel~~release'
SOFTWARE_DOWNLOADS_URL='https://download.svc.ui.com/v1/software-downloads'
RELEASE_NOTES_BASE='https://community.ui.com/releases/r/uosserver'
RELEASES_RSS_URL="${UOS_RELEASES_RSS_URL:-https://community.ui.com/rss/releases/UniFi-OS-Server/76650b06-fc47-4892-9c12-25c64c39f842}"

usage() { awk 'NR > 1 && /^#/ { sub(/^# ?/, ""); print; next } NR > 1 { exit }' "${BASH_SOURCE[0]}"; }

format="env"
check=false
from_file=""
rss_from_file=""
source=auto
while [ $# -gt 0 ]; do
  case "$1" in
    --json) format=json ;;
    --check) check=true ;;
    --from-file) from_file="${2:?--from-file needs a path}"; shift ;;
    --rss-from-file) rss_from_file="${2:?--rss-from-file needs a path}"; shift ;;
    --source) source="${2:?--source needs fw-update|software-downloads}"; shift ;;
    -h|--help) usage; exit 0 ;;
    *) echo "unknown argument: $1" >&2; usage >&2; exit 1 ;;
  esac
  shift
done

command -v jq >/dev/null || { echo "ERROR: jq is required" >&2; exit 1; }

# Both normalizers emit a flat list of Linux installers:
#   [{version, platform: linux-x64|linux-arm64, url, sha256, size, released}]
# shellcheck disable=SC2016
JQ_FW_UPDATE='
  [._embedded.firmware[]?
   | select(.platform == "linux-x64" or .platform == "linux-arm64")
   | {version: (.version | ltrimstr("v")), platform, url: ._links.data.href,
      sha256: (.sha256_checksum // ""), size: .file_size,
      released: ((.created // "")[0:10])}]'
# shellcheck disable=SC2016
JQ_SOFTWARE_DOWNLOADS='
  (if type == "array" then . else (.downloads // .data // []) end)
  | [.[]
     | select(any(.products[]?; .slug == "unifi-os-server"))
     | (.filename // (.file_url | split("/") | last)) as $f
     | (if ($f | test("-linux-x64-")) then "linux-x64"
        elif ($f | test("-linux-arm64-")) then "linux-arm64"
        else empty end) as $p
     | {version, platform: $p, url: .file_url, sha256: "", size: null,
        released: (.date_published // "")}]'

fetch() {
  curl -fsSL --retry 2 --retry-delay 2 --connect-timeout 10 --max-time 60 "$1"
}

# announced_version: newest UniFi OS Server version in the releases RSS. Best effort:
# any failure warns on stderr and prints nothing. Item titles are
# <title><![CDATA[UniFi OS Server 6.0.24]]></title>; the channel title has no version.
# Titles are matched one tag at a time (grep -o), so a feed minified onto one line still yields every item.
# A title with a suffix ("6.0.25 (Beta)", "-rc1") is not a release and doesn't match.
announced_version() {
  local feed v
  if [ -n "$rss_from_file" ]; then
    feed="$(cat "$rss_from_file")" || { echo "WARN: cannot read RSS file $rss_from_file; announced release unknown" >&2; return 0; }
  else
    feed="$(curl -fsSL --retry 2 --retry-delay 2 --connect-timeout 10 --max-time 20 "$RELEASES_RSS_URL")" || { echo "WARN: releases RSS unreachable; announced release unknown" >&2; return 0; }
  fi
  v="$(printf '%s\n' "$feed" \
    | grep -oE '<title>(<!\[CDATA\[)?UniFi OS Server [0-9]+(\.[0-9]+)*(\]\]>)?</title>' \
    | sed -E 's/^.*UniFi OS Server ([0-9.]+).*$/\1/' \
    | sort -V | tail -n1)" || v=""
  [ -n "$v" ] || echo "WARN: no UniFi OS Server version found in the releases RSS" >&2
  printf '%s' "$v"
}

normalize() { # <fw-update|software-downloads>  (JSON on stdin)
  case "$1" in
    fw-update) jq -c "$JQ_FW_UPDATE" ;;
    software-downloads) jq -c "$JQ_SOFTWARE_DOWNLOADS" ;;
    *) echo "ERROR: unknown source '$1'" >&2; return 1 ;;
  esac
}

assets=""
if [ -n "$from_file" ]; then
  [ -r "$from_file" ] || { echo "ERROR: cannot read $from_file" >&2; exit 1; }
  if [ "$source" = auto ]; then
    if jq -e 'has("_embedded")?' "$from_file" >/dev/null 2>&1; then source=fw-update; else source=software-downloads; fi
  fi
  assets="$(normalize "$source" < "$from_file" 2>/dev/null)" \
    || { echo "ERROR: $from_file is not a fw-update or software-downloads API response" >&2; exit 1; }
else
  requested="$source"
  if [ "$requested" = auto ] || [ "$requested" = fw-update ]; then
    if raw="$(fetch "$FW_UPDATE_URL")"; then
      if assets="$(printf '%s' "$raw" | normalize fw-update 2>/dev/null)"; then
        source=fw-update
      else
        assets=""
        echo "WARN: fw-update API returned an unparseable response" >&2
      fi
    else
      echo "WARN: fw-update API unreachable" >&2
    fi
  fi
  if { [ -z "$assets" ] || [ "$assets" = "[]" ]; } \
      && { [ "$requested" = auto ] || [ "$requested" = software-downloads ]; }; then
    if raw="$(fetch "$SOFTWARE_DOWNLOADS_URL")"; then
      if assets="$(printf '%s' "$raw" | normalize software-downloads 2>/dev/null)"; then
        source=software-downloads
        echo "WARN: using download.svc.ui.com fallback — no sha256 checksums available" >&2
      else
        assets=""
        echo "WARN: download.svc.ui.com returned an unparseable response" >&2
      fi
    else
      echo "WARN: download.svc.ui.com unreachable" >&2
    fi
  fi
  if [ -z "$assets" ]; then
    cat >&2 <<EOF
ERROR: no usable response from Ubiquiti's release APIs (network policy?).
Fetch the metadata on a machine with access and pass it in:
  curl -s '$FW_UPDATE_URL' > fw-update.json
  $0 --from-file fw-update.json
EOF
    exit 1
  fi
fi

if [ "$(printf '%s' "$assets" | jq length)" -eq 0 ]; then
  echo "ERROR: no Linux UniFi OS Server installers found in the $source response" >&2
  exit 1
fi

# firmware-latest reports the newest build per platform, so one arch can lag
# the other; only the newest version is kept, so say what gets dropped.
printf '%s' "$assets" | jq -r '
  (map(.version) | max_by(split(".") | map(tonumber? // 0))) as $v
  | .[] | select(.version != $v)
  | "WARN: \(.platform) is still at \(.version) (latest is \($v)); it is omitted"' >&2

# Keep only the newest version (numeric compare, not string compare).
release="$(printf '%s' "$assets" | jq -c --arg notes "$RELEASE_NOTES_BASE" --arg source "$source" '
  (max_by(.version | split(".") | map(tonumber? // 0)) | .version) as $v
  | [.[] | select(.version == $v)] as $a
  | {version: $v,
     released: ([$a[].released | select(. != "")] | first // ""),
     release_notes_url: "\($notes)/\($v)",
     source: $source,
     assets: ($a | unique_by(.platform) | map(del(.version, .released)))}')"

asset_field() { # <platform> <field>
  printf '%s' "$release" | jq -r --arg p "$1" --arg f "$2" \
    '(.assets[] | select(.platform == $p) | .[$f]) // "" | tostring | if . == "null" then "" else . end'
}

latest="$(printf '%s' "$release" | jq -r .version)"

if [ "$check" = true ]; then
  [ -r "$VERSION_FILE" ] || { echo "ERROR: $VERSION_FILE not found" >&2; exit 1; }
  current="$(sed -n 's/^UOS_VERSION=//p' "$VERSION_FILE")"
  newest="$(printf '%s\n%s\n' "$current" "$latest" | sort -V | tail -n1)"
  update=false
  if [ "$current" != "$latest" ] && [ "$newest" = "$latest" ]; then update=true; fi
  echo "current=$current"
  echo "latest=$latest"
  echo "update_available=$update"
  echo "release_notes_url=$RELEASE_NOTES_BASE/$latest"
  echo "announced=$(announced_version)"
  [ "$update" = true ] && exit 10
  exit 0
fi

if [ "$format" = json ]; then
  printf '%s' "$release" | jq .
  exit 0
fi

cat <<EOF
UOS_VERSION=$latest
UOS_RELEASED=$(printf '%s' "$release" | jq -r .released)
UOS_INSTALLER_URL_AMD64=$(asset_field linux-x64 url)
UOS_INSTALLER_SHA256_AMD64=$(asset_field linux-x64 sha256)
UOS_INSTALLER_URL_ARM64=$(asset_field linux-arm64 url)
UOS_INSTALLER_SHA256_ARM64=$(asset_field linux-arm64 sha256)
UOS_RELEASE_NOTES_URL=$RELEASE_NOTES_BASE/$latest
EOF
