#!/bin/bash
#
# Regression tests for open-tabs.
#
# Safe to run: osascript, curl and pgrep are replaced with stubs that only record how
# they were called, so no Chrome tabs open and no network requests are made.
#
# Usage:
#   tests/run-tests.sh                     # test ./open-tabs
#   tests/run-tests.sh path/to/open-tabs   # test another copy (e.g. an older version)

set -uo pipefail  # no -e: a failed check is counted, not fatal

REPO_DIR="$(cd "$(dirname "$0")/.." && pwd)"
SCRIPT="${1:-$REPO_DIR/open-tabs}"
SCRIPT="$(cd "$(dirname "$SCRIPT")" && pwd)/$(basename "$SCRIPT")"

WORK=$(mktemp -d "${TMPDIR:-/tmp}/open-tabs-tests.XXXXXX") || exit 1
trap 'rm -rf "$WORK"' EXIT
STUBS="$WORK/stubs"
LOG="$WORK/log"
mkdir -p "$STUBS"

# ── Stubs ────────────────────────────────────────────────────────────

# osascript: saves each call's arguments (NUL-separated) and the script it was given
cat > "$STUBS/osascript" <<'STUB'
#!/bin/bash
n=$(( $(cat "$STUB_LOG/osascript.count" 2>/dev/null || echo 0) + 1 ))
echo "$n" > "$STUB_LOG/osascript.count"
printf '%s\0' "$@" > "$STUB_LOG/osascript.$n.args"
cat > "$STUB_LOG/osascript.$n.source"
STUB

# curl: saves its arguments and prints a fake HTTP status
cat > "$STUBS/curl" <<'STUB'
#!/bin/bash
printf '%s\0' "$@" > "$STUB_LOG/curl.args"
printf '%s' "$STUB_HTTP_CODE"
STUB

# pgrep: Chrome is "not running"
cat > "$STUBS/pgrep" <<'STUB'
#!/bin/bash
exit 1
STUB

chmod +x "$STUBS"/*

# Never run a test if a real tool could be reached instead of its stub
for tool in osascript curl pgrep; do
  found=$(PATH="$STUBS:$PATH"; command -v "$tool")
  if [[ "$found" != "$STUBS/$tool" ]]; then
    echo "Refusing to run: '$tool' resolves to '$found', not the stub." >&2
    exit 1
  fi
done

# ── Helpers ──────────────────────────────────────────────────────────

# run [--input TEXT] [--http CODE] ARGS...
# Runs open-tabs from $WORK with the stubs first on PATH. Sets OUT and RC.
run() {
  local input="" http="200"
  while [[ $# -gt 0 ]]; do
    case "$1" in
      --input) input=$2; shift 2 ;;
      --http)  http=$2;  shift 2 ;;
      *) break ;;
    esac
  done
  rm -rf "$LOG"
  mkdir -p "$LOG"
  printf '%s' "$input" > "$WORK/stdin"
  OUT=$(cd "$WORK" && STUB_LOG="$LOG" STUB_HTTP_CODE="$http" PATH="$STUBS:$PATH" \
    "$SCRIPT" "$@" < "$WORK/stdin" 2>&1)
  RC=$?
}

PASS=0
FAIL=0

# check DESCRIPTION COMMAND...: passes if COMMAND succeeds
check() {
  local desc=$1
  shift
  if "$@"; then
    PASS=$(( PASS + 1 ))
    printf '  ok    %s\n' "$desc"
  else
    FAIL=$(( FAIL + 1 ))
    printf '  FAIL  %s\n' "$desc"
    printf '%s\n' "$OUT" | head -12 | sed 's/^/        | /'
  fi
}

osascript_calls() { cat "$LOG/osascript.count" 2>/dev/null || echo 0; }
curl_called()     { [[ -e "$LOG/curl.args" ]]; }
curl_not_called() { ! curl_called; }
nothing_ran()     { [[ "$(osascript_calls)" == 0 ]] && ! curl_called; }
rc_is()           { [[ "$RC" == "$1" ]]; }
output_has()      { [[ "$OUT" == *"$1"* ]]; }
output_lacks()    { [[ "$OUT" != *"$1"* ]]; }
tabs_opened()     { [[ "$(osascript_calls)" == $(( $1 + 1 )) ]]; }  # +1 for the "ready Chrome" call

# args_are FILE ARG...: the recorded argument list is exactly ARG...
args_are() {
  local file=$1
  shift
  [[ -e "$file" ]] && cmp -s "$file" <(printf '%s\0' "$@")
}

# curl_arg_pair FLAG VALUE: curl got FLAG immediately followed by VALUE
curl_arg_pair() {
  local prev="" a
  [[ -e "$LOG/curl.args" ]] || return 1
  while IFS= read -r -d '' a; do
    [[ "$prev" == "$1" && "$a" == "$2" ]] && return 0
    prev=$a
  done < "$LOG/curl.args"
  return 1
}

rejected_with() { rc_is 1 && output_has "$1" && nothing_ran; }
aborted_after_warning() { rc_is 0 && output_has "Warning" && output_has "Aborted." && [[ "$(osascript_calls)" == 0 ]]; }

echo "Testing: $SCRIPT"

# ── Normal run ───────────────────────────────────────────────────────

echo
echo "Normal run"
run https://example.com 3
REFERENCE_SOURCE="$WORK/reference.applescript"
cp "$LOG/osascript.2.source" "$REFERENCE_SOURCE" 2>/dev/null || : > "$REFERENCE_SOURCE"

source_lacks_url()     { ! grep -qF "example.com" "$REFERENCE_SOURCE"; }
source_reads_argv()    { grep -qF "item 1 of argv" "$REFERENCE_SOURCE"; }
setup_call_has_no_url() { ! grep -qF "example.com" "$LOG/osascript.1.source" && args_are "$LOG/osascript.1.args"; }

check "exits 0" rc_is 0
check "opens 3 tabs" tabs_opened 3
check "tab script gets the URL as an argument" args_are "$LOG/osascript.2.args" - https://example.com
check "URL never appears in the AppleScript source" source_lacks_url
check "AppleScript source reads the URL from argv" source_reads_argv
check "the 'ready Chrome' script gets no URL at all" setup_call_has_no_url
check "curl gets the URL as one argument" curl_arg_pair --url https://example.com
check "curl only allows http/https" curl_arg_pair --proto =http,https
check "curl only follows redirects to http/https" curl_arg_pair --proto-redir =http,https
check "curl follows at most 10 redirects" curl_arg_pair --max-redirs 10

# ── URL normalization ────────────────────────────────────────────────

echo
echo "URL normalization"
run example.com 1
check "no scheme gets https://" args_are "$LOG/osascript.2.args" - https://example.com
run HTTPS://Example.com/Path 1
check "uppercase scheme is accepted and lowercased" args_are "$LOG/osascript.2.args" - https://Example.com/Path
run localhost:3000 1 --no-verify
check "host:port isn't mistaken for a scheme" args_are "$LOG/osascript.2.args" - https://localhost:3000
check "--no-verify makes no request" curl_not_called
run http://127.0.0.1:8080/x 1 --no-verify
check "plain http:// is kept" args_are "$LOG/osascript.2.args" - http://127.0.0.1:8080/x

# ── Unusual and hostile URLs ─────────────────────────────────────────

PAYLOADS=(
  'https://example.com/search?q=a+b&lang=en#results'
  'https://example.com/a b%20c'
  'https://example.com/"quoted"'
  "https://example.com/it's"
  'https://example.com/back\slash\"'
  'https://example.com/"} & (do shell script "touch INJECTED") & {"'
  'https://example.com/" & (do shell script "touch INJECTED") & "'
  'https://example.com/¬ -- (* end run *) end tell'
  'https://example.com/$(touch INJECTED)`touch INJECTED`'
)

# stays_data URL: the last run passed URL through untouched, as data
stays_data() {
  local url=$1
  rc_is 0 || { echo "        exit code $RC"; return 1; }
  args_are "$LOG/osascript.2.args" - "$url" || { echo "        osascript didn't get the exact URL as an argument"; return 1; }
  cmp -s "$LOG/osascript.2.source" "$REFERENCE_SOURCE" || { echo "        AppleScript source changed with the URL"; return 1; }
  curl_arg_pair --url "$url" || { echo "        curl didn't get the exact URL as one argument"; return 1; }
  [[ ! -e "$WORK/INJECTED" ]] || { echo "        an injected command ran"; return 1; }
}

echo
echo "Unusual and hostile URLs are passed as data, never as code"
for url in "${PAYLOADS[@]}"; do
  run "$url" 1
  check "${url#https://example.com}" stays_data "$url"
done

echo
echo "Real osascript: arguments arrive as plain strings (no app is contacted)"
if [[ -x /usr/bin/osascript ]]; then
  printf 'on run argv\n    return item 1 of argv\nend run\n' > "$WORK/echo-arg.applescript"
  argv_round_trips() {
    local got
    got=$(cd "$WORK" && /usr/bin/osascript - "$1" < "$WORK/echo-arg.applescript" 2>&1)
    [[ "$got" == "$1" && ! -e "$WORK/INJECTED" ]]
  }
  for url in "${PAYLOADS[@]}" $'https://example.com/"\ndo shell script "touch INJECTED"\n"'; do
    OUT="(argument did not round-trip)"
    label=${url#https://example.com}
    check "${label//$'\n'/\\n}" argv_round_trips "$url"
  done
else
  echo "  skip  /usr/bin/osascript not found"
fi

# ── Rejected before anything runs ────────────────────────────────────

echo
echo "Bad input is rejected before any request or tab"
run $'https://example.com/a\nb' 1;         check "newline in URL" rejected_with "control characters"
run $'https://example.com/a\tb' 1;         check "tab in URL" rejected_with "control characters"
run $'https://example.com/\e[31mred' 1;    check "terminal escape code in URL" rejected_with "control characters"
run file:///etc/passwd 1;                  check "file://" rejected_with "only http:// and https://"
run 'javascript:alert(1)' 1;               check "javascript:" rejected_with "only http:// and https://"
run ftp://example.com 1;                   check "ftp://" rejected_with "only http:// and https://"
run 'data:text/html,hi' 1;                 check "data:" rejected_with "only http:// and https://"
run chrome://settings 1;                   check "chrome://" rejected_with "only http:// and https://"
run mailto:someone@example.com 1;          check "mailto:" rejected_with "only http:// and https://"
run https:// 1;                            check "https:// with no site" rejected_with "not a valid URL"
run https:///path 1;                       check "https:///path" rejected_with "not a valid URL"
run https:example.com 1;                   check "https: without //" rejected_with "not a valid URL"
run '' 1;                                  check "empty URL" rejected_with "not a valid URL"
run --dryrun 3;                            check "mistyped flag in the URL spot" rejected_with "unknown option"
run example.com;                           check "missing count" rejected_with "expected 2 arguments"
run example.com 3 extra;                   check "extra argument" rejected_with "expected 2 arguments"

echo
echo "Tab count"
for bad in 0 -1 abc 3.5 007 ''; do
  run example.com "$bad"
  check "count '$bad'" rejected_with "positive integer"
done
run example.com 26;                        check "26 is over the limit" rejected_with "exceeds the maximum of 25"
run example.com 18446744073709551621;      check "huge count that wraps to 5 in bash math" rejected_with "exceeds the maximum of 25"
run example.com 99999999999999999999;      check "huge count" rejected_with "exceeds the maximum of 25"

run https://example.com 14   # stdin is empty, so a prompt here would stop the run
check "14 tabs: all opened without a prompt" tabs_opened 14
check "14 tabs: resource notice shown" output_has "Note:"
run --input $'y\n' https://example.com 25
check "25 tabs, answer y: all 25 opened" tabs_opened 25
run --input $'n\n' https://example.com 25
check "25 tabs, answer n: no request, no tabs" nothing_ran
run https://example.com 25
check "25 tabs, stdin closed: no request, no tabs" nothing_ran

# ── Dry run ──────────────────────────────────────────────────────────

echo
echo "Dry run"
run https://example.com 3 --dry-run
check "exits 0" rc_is 0
check "no request and no tabs" nothing_ran
check "says the URL won't be contacted" output_has "won't be contacted"
run --dry-run example.com 20
check "20 tabs: no prompt, nothing runs" nothing_ran
check "20 tabs: reports that a real run would ask first" output_has "Confirm: yes"
check "20 tabs: never prompts" output_lacks "Continue?"
run example.com 5 --dry-run --no-verify
check "reports --no-verify" output_has "Verify:  no (--no-verify)"
run example.com 26 --dry-run;              check "still enforces the tab limit" rejected_with "exceeds the maximum"
run 'javascript:alert(1)' 2 --dry-run;     check "still rejects bad URLs" rejected_with "only http:// and https://"

# ── Reachability responses ───────────────────────────────────────────

echo
echo "Reachability check responses"
for code in 000 302 404 500; do
  run --http "$code" --input $'n\n' https://example.com 2
  check "HTTP $code: warns, and 'n' opens nothing" aborted_after_warning
done
run --http 404 --input $'y\n' https://example.com 2
check "HTTP 404, answer y: tabs open anyway" tabs_opened 2
run --http 200 https://example.com 2
check "HTTP 200: no warning" output_lacks "Warning"

# ── Help and version ─────────────────────────────────────────────────

echo
echo "Help and version"
run --help;     check "--help runs nothing" nothing_ran
run --version;  check "--version prints the version" output_has "open-tabs v"

echo
echo "$PASS passed, $FAIL failed"
(( FAIL == 0 ))
