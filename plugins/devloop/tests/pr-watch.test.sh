#!/bin/sh
# Tests pr-watch's gate without gh, auth or the network, mostly by exit code since loops branch on it.
#
#   sh plugins/devloop/tests/pr-watch.test.sh

set -u
HERE=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
BIN=$HERE/../bin/pr-watch
TMP=${TMPDIR:-/tmp}/pr-watch-test.$$
mkdir -p "$TMP"
trap 'rm -rf "$TMP"' EXIT INT TERM

PASS='[{"__typename":"CheckRun","name":"build","status":"COMPLETED","conclusion":"SUCCESS"}]'
FAIL='[{"__typename":"CheckRun","name":"build","status":"COMPLETED","conclusion":"SUCCESS"},{"__typename":"CheckRun","name":"test","status":"COMPLETED","conclusion":"FAILURE"}]'
PEND='[{"__typename":"CheckRun","name":"build","status":"IN_PROGRESS","conclusion":null}]'
CTXP='[{"__typename":"StatusContext","context":"ci/legacy","state":"SUCCESS"}]'
CTXF='[{"__typename":"StatusContext","context":"ci/legacy","state":"FAILURE"}]'
CTXQ='[{"__typename":"StatusContext","context":"ci/legacy","state":"PENDING"}]'

fails=0 ran=0

# case <name> <want-exit> <isDraft> <state> <mergeable> <mergeStateStatus> <review> <rollup>
case_() {
  name=$1 want=$2
  cat > "$TMP/$name.json" <<EOF
{"number":42,"title":"Add a thing that works","isDraft":$3,"state":"$4",
 "mergeable":"$5","mergeStateStatus":"$6","reviewDecision":$7,
 "statusCheckRollup":$8,"reviewThreads":[]}
EOF
  assert "$name" "$want"
}

assert() {
  ran=$((ran + 1))
  out=$(PR_WATCH_JSON="$TMP/$1.json" sh "$BIN" 2>&1); rc=$?
  if [ "$rc" -eq "$2" ]; then
    printf 'ok   %-22s exit %s\n' "$1" "$rc"
  else
    fails=$((fails + 1))
    printf 'FAIL %-22s exit %s, wanted %s\n' "$1" "$rc" "$2"
    printf '%s\n' "$out" | sed 's/^/       | /'
  fi
}

case_ clean-approved    0 false OPEN MERGEABLE CLEAN     '"APPROVED"'        "$PASS"
case_ clean-noreview    0 false OPEN MERGEABLE CLEAN     'null'              "$PASS"
case_ clean-reviewreq   0 false OPEN MERGEABLE CLEAN     '"REVIEW_REQUIRED"' "$PASS"
case_ no-checks         0 false OPEN MERGEABLE CLEAN     'null'              '[]'
case_ has-hooks         0 false OPEN MERGEABLE HAS_HOOKS '"APPROVED"'        "$PASS"
case_ ctx-pass          0 false OPEN MERGEABLE CLEAN     'null'              "$CTXP"
# A pending required review is the only block, so this is ready to hand to a reviewer.
case_ blocked-reviewreq 0 false OPEN MERGEABLE BLOCKED   '"REVIEW_REQUIRED"' "$PASS"

# An approved PR that is still BLOCKED has an unmet check or ruleset.
case_ blocked-approved  1 false OPEN   MERGEABLE   BLOCKED  '"APPROVED"'          "$PASS"
case_ behind            1 false OPEN   MERGEABLE   BEHIND   'null'                "$PASS"
case_ unstable          1 false OPEN   MERGEABLE   UNSTABLE 'null'                "$PASS"
case_ dirty             1 false OPEN   CONFLICTING DIRTY    'null'                "$PASS"
case_ mergeable-unknown 1 false OPEN   UNKNOWN     UNKNOWN  'null'                "$PASS"
case_ draft             1 true  OPEN   MERGEABLE   DRAFT    'null'                "$PASS"
case_ failed-checks     1 false OPEN   MERGEABLE   UNSTABLE 'null'                "$FAIL"
case_ pending-checks    1 false OPEN   MERGEABLE   UNSTABLE 'null'                "$PEND"
case_ changes-requested 1 false OPEN   MERGEABLE   BLOCKED  '"CHANGES_REQUESTED"' "$PASS"
case_ merged            1 false MERGED MERGEABLE   CLEAN    '"APPROVED"'          "$PASS"
case_ closed            1 false CLOSED UNKNOWN     UNKNOWN  'null'                "$PASS"
case_ ctx-fail          1 false OPEN   MERGEABLE   UNSTABLE 'null'                "$CTXF"
case_ ctx-pending       1 false OPEN   MERGEABLE   UNSTABLE 'null'                "$CTXQ"

# exit 2: could not tell, never 0
echo '{ not json'  > "$TMP/malformed.json"; assert malformed 2
: > "$TMP/empty.json";                      assert empty     2

# Tab is IFS whitespace, so an empty or tab-bearing field can shift the later ones.
printf '%s\n' '{"number":7,"title":"\tfix\ttabs","isDraft":false,"state":"OPEN","mergeable":"MERGEABLE","mergeStateStatus":"CLEAN","reviewDecision":null,"statusCheckRollup":[]}' > "$TMP/tab-title.json"
assert tab-title 0
printf '%s\n' '{"number":8,"title":"","isDraft":false,"state":"OPEN","mergeable":"MERGEABLE","mergeStateStatus":"CLEAN","reviewDecision":null,"statusCheckRollup":[]}' > "$TMP/empty-title.json"
assert empty-title 0

mkprov() {
  cat > "$TMP/prov" <<PROV
#!/bin/sh
echo "\$@" >> "$TMP/prov.log"
case "\$1" in
  list) printf '42\\n43\\n' ;;
  view) cat "$TMP/$1.json" ;;
  wait) exit ${2:-3} ;;
  mark) printf '!' ;;
  *) exit 2 ;;
esac
PROV
  chmod +x "$TMP/prov"
}

prov_assert() {
  ran=$((ran + 1))
  out=$(PR_WATCH_PROVIDER="$TMP/prov" sh "$BIN" ${3:-} 2>&1); rc=$?
  if [ "$rc" -eq "$2" ]; then printf 'ok   %-22s exit %s\n' "$1" "$rc"
  else fails=$((fails + 1)); printf 'FAIL %-22s exit %s, wanted %s\n' "$1" "$rc" "$2"
       printf '%s\n' "$out" | sed 's/^/       | /'; fi
}

: > "$TMP/prov.log"; mkprov clean-approved
prov_assert provider-view 0

ran=$((ran + 1))
: > "$TMP/prov.log"; mkprov clean-approved
PR_WATCH_PROVIDER="$TMP/prov" sh "$BIN" 42 >/dev/null 2>&1
if grep -qx 'view 42' "$TMP/prov.log"
then printf 'ok   %-22s\n' provider-gets-id
else fails=$((fails + 1)); printf 'FAIL %-22s log: %s\n' provider-gets-id "$(cat "$TMP/prov.log")"; fi

ran=$((ran + 1))
: > "$TMP/prov.log"; mkprov clean-approved
out=$(PR_WATCH_PROVIDER="$TMP/prov" sh "$BIN" --all 2>&1)
if grep -qx list "$TMP/prov.log" && grep -qx 'view 42' "$TMP/prov.log" && grep -qx 'view 43' "$TMP/prov.log"
then printf 'ok   %-22s\n' provider-all-lists
else fails=$((fails + 1)); printf 'FAIL %-22s log: %s\n' provider-all-lists "$(cat "$TMP/prov.log" | tr '\n' ' ')"; fi

ran=$((ran + 1))
cat > "$TMP/broken" <<'BROKEN'
#!/bin/sh
exit 9
BROKEN
chmod +x "$TMP/broken"
PR_WATCH_PROVIDER="$TMP/broken" sh "$BIN" >/dev/null 2>&1
if [ $? -eq 2 ]; then printf 'ok   %-22s exit 2\n' provider-fails
else fails=$((fails + 1)); printf 'FAIL %-22s did not report 2\n' provider-fails; fi

ran=$((ran + 1))
PR_WATCH_PROVIDER="$TMP/does-not-exist" sh "$BIN" >/dev/null 2>&1
if [ $? -eq 2 ]; then printf 'ok   %-22s exit 2\n' provider-missing
else fails=$((fails + 1)); printf 'FAIL %-22s did not report 2\n' provider-missing; fi

# PR_WATCH_JSON must beat a provider, or an exported PR_WATCH_PROVIDER would change fixture results.
ran=$((ran + 1))
mkprov behind
out=$(PR_WATCH_JSON="$TMP/clean-approved.json" PR_WATCH_PROVIDER="$TMP/prov" sh "$BIN" 2>&1)
if [ $? -eq 0 ]; then printf 'ok   %-22s file seam wins\n' provider-vs-json
else fails=$((fails + 1)); printf 'FAIL %-22s provider overrode PR_WATCH_JSON\n' provider-vs-json; fi

ran=$((ran + 1))
: > "$TMP/prov.log"; mkprov clean-approved 0
out=$(PR_WATCH_PROVIDER="$TMP/prov" sh "$BIN" 42 --wait 2>&1); rc=$?
if grep -qx 'wait 42' "$TMP/prov.log" && [ "$rc" -eq 0 ] \
   && printf '%s' "$out" | grep -q 'READY TO MERGE'
then printf 'ok   %-22s exit 0, verdict printed\n' provider-wait-used
else fails=$((fails + 1)); printf 'FAIL %-22s exit %s log: %s out: %s\n' provider-wait-used "$rc" "$(cat "$TMP/prov.log" | tr '\n' ' ')" "$out"; fi

# A provider that exits 3 from wait opts out, and pr-watch polls view instead.
ran=$((ran + 1))
: > "$TMP/prov.log"
cat > "$TMP/pollprov" <<POLL
#!/bin/sh
echo "\$@" >> "$TMP/prov.log"
case "\$1" in
  wait) exit 3 ;;
  view) n=\$(grep -c '^view' "$TMP/prov.log")
        if [ "\$n" -lt 2 ]; then cat "$TMP/pending-checks.json"
        else cat "$TMP/clean-approved.json"; fi ;;
esac
POLL
chmod +x "$TMP/pollprov"
out=$(PR_WATCH_PROVIDER="$TMP/pollprov" PR_WATCH_INTERVAL=0 sh "$BIN" 42 --wait 2>&1); rc=$?
if [ "$rc" -eq 0 ] && [ "$(grep -c '^view' "$TMP/prov.log")" -ge 2 ]
then printf 'ok   %-22s polled to settled\n' provider-wait-polls
else fails=$((fails + 1)); printf 'FAIL %-22s exit %s, views %s\n' provider-wait-polls "$rc" "$(grep -c '^view' "$TMP/prov.log")"; fi

# A broken provider must never produce exit 0.
badprov() { printf '#!/bin/sh\n%s\n' "$1" > "$TMP/bad"; chmod +x "$TMP/bad"; }
bad_assert() {
  ran=$((ran + 1))
  PR_WATCH_PROVIDER="$TMP/bad" sh "$BIN" ${3:-} >/dev/null 2>&1; rc=$?
  if [ "$rc" -eq "$2" ]; then printf 'ok   %-22s exit %s\n' "$1" "$rc"
  else fails=$((fails + 1)); printf 'FAIL %-22s exit %s, wanted %s\n' "$1" "$rc" "$2"; fi
}

badprov 'exit 0'
bad_assert view-silent-zero 2

badprov 'cat '"$TMP"'/clean-approved.json; exit 1'
bad_assert view-json-but-fails 2

# A directory passes -x, so the message is asserted as well as the exit code.
ran=$((ran + 1))
out=$(PR_WATCH_PROVIDER="$TMP" sh "$BIN" 2>&1); rc=$?
if [ "$rc" -eq 2 ] && printf '%s' "$out" | grep -q 'not an executable file' \
   && ! printf '%s' "$out" | grep -q 'Permission denied'
then printf 'ok   %-22s exit 2, names the variable\n' provider-is-a-dir
else fails=$((fails + 1)); printf 'FAIL %-22s exit %s: %s\n' provider-is-a-dir "$rc" "$out"; fi

ran=$((ran + 1))
mkprov clean-approved; cp "$TMP/prov" "$TMP/onpath"
out=$(PATH="$TMP:$PATH" PR_WATCH_PROVIDER=onpath sh "$BIN" 2>&1); rc=$?
if [ "$rc" -eq 0 ]; then printf 'ok   %-22s resolved on PATH\n' provider-bare-name
else fails=$((fails + 1)); printf 'FAIL %-22s exit %s: %s\n' provider-bare-name "$rc" "$out"; fi

# An empty list with a non-zero unknown verb means no open PRs.
badprov 'case "$1" in list) exit 0 ;; *) exit 2 ;; esac'
bad_assert list-empty-is-zero 0 --all

ran=$((ran + 1))
mkprov clean-approved
PR_WATCH_INTERVAL=abc PR_WATCH_PROVIDER="$TMP/prov" sh "$BIN" 42 --wait >/dev/null 2>&1
if [ $? -eq 2 ]; then printf 'ok   %-22s exit 2\n' bad-interval
else fails=$((fails + 1)); printf 'FAIL %-22s\n' bad-interval; fi
ran=$((ran + 1))
PR_WATCH_TIMEOUT=abc PR_WATCH_PROVIDER="$TMP/prov" sh "$BIN" 42 --wait >/dev/null 2>&1
if [ $? -eq 2 ]; then printf 'ok   %-22s exit 2\n' bad-timeout
else fails=$((fails + 1)); printf 'FAIL %-22s\n' bad-timeout; fi

ran=$((ran + 1))
: > "$TMP/prov.log"; mkprov clean-approved
PR_WATCH_JSON="$TMP/clean-approved.json" PR_WATCH_PROVIDER="$TMP/prov" sh "$BIN" --all >/dev/null 2>&1
if [ ! -s "$TMP/prov.log" ]; then printf 'ok   %-22s provider untouched\n' all-json-wins
else fails=$((fails + 1)); printf 'FAIL %-22s log: %s\n' all-json-wins "$(tr '\n' ' ' < "$TMP/prov.log")"; fi

ran=$((ran + 1))
cat > "$TMP/mixed" <<MIXED
#!/bin/sh
case "\$1" in
  list) printf '42\\n43\\n' ;;
  view) if [ "\$2" = 42 ]; then cat "$TMP/behind.json"; else exit 1; fi ;;
  *) exit 2 ;;
esac
MIXED
chmod +x "$TMP/mixed"
PR_WATCH_PROVIDER="$TMP/mixed" sh "$BIN" --all >/dev/null 2>&1
if [ $? -eq 2 ]; then printf 'ok   %-22s exit 2 beats 1\n' all-worst-wins
else fails=$((fails + 1)); printf 'FAIL %-22s\n' all-worst-wins; fi

# Unreadable first: a later not-ready PR must not lower the 2 to a 1.
ran=$((ran + 1))
cat > "$TMP/mixed2" <<MIXED2
#!/bin/sh
case "\$1" in
  list) printf '42\\n43\\n' ;;
  view) if [ "\$2" = 43 ]; then cat "$TMP/behind.json"; else exit 1; fi ;;
  *) exit 2 ;;
esac
MIXED2
chmod +x "$TMP/mixed2"
PR_WATCH_PROVIDER="$TMP/mixed2" sh "$BIN" --all >/dev/null 2>&1
if [ $? -eq 2 ]; then printf 'ok   %-22s unreadable first still 2\n' all-worst-wins-rev
else fails=$((fails + 1)); printf 'FAIL %-22s\n' all-worst-wins-rev; fi

ran=$((ran + 1))
cat > "$TMP/allliar" <<LIAR
#!/bin/sh
case "\$1" in
  list) printf '42\\n' ;;
  view) cat "$TMP/clean-approved.json"; exit 1 ;;
  *) exit 2 ;;
esac
LIAR
chmod +x "$TMP/allliar"
PR_WATCH_PROVIDER="$TMP/allliar" sh "$BIN" --all >/dev/null 2>&1
if [ $? -eq 2 ]; then printf 'ok   %-22s exit 2\n' all-view-json-but-fails
else fails=$((fails + 1)); printf 'FAIL %-22s\n' all-view-json-but-fails; fi

# A default arm that rejects wait must still be polled.
ran=$((ran + 1))
: > "$TMP/prov.log"
cat > "$TMP/nowaitarm" <<NW
#!/bin/sh
echo "\$@" >> "$TMP/prov.log"
case "\$1" in
  view) n=\$(grep -c '^view' "$TMP/prov.log")
        if [ "\$n" -lt 2 ]; then cat "$TMP/pending-checks.json"
        else cat "$TMP/clean-approved.json"; fi ;;
  *) exit 2 ;;
esac
NW
chmod +x "$TMP/nowaitarm"
out=$(PR_WATCH_PROVIDER="$TMP/nowaitarm" PR_WATCH_INTERVAL=1 PR_WATCH_TIMEOUT=20 sh "$BIN" 42 --wait 2>&1); rc=$?
if [ "$rc" -eq 0 ] && [ "$(grep -c '^view' "$TMP/prov.log")" -ge 2 ]
then printf 'ok   %-22s no wait arm still polls\n' wait-default-arm-polls
else fails=$((fails + 1)); printf 'FAIL %-22s exit %s, views %s\n' wait-default-arm-polls "$rc" "$(grep -c '^view' "$TMP/prov.log")"; fi

# A provider that also exits 0 on an unknown verb cannot be trusted when its list is empty.
ran=$((ran + 1))
badprov 'case "$1" in list) exit 0 ;; esac'
PR_WATCH_PROVIDER="$TMP/bad" sh "$BIN" --all >/dev/null 2>&1
if [ $? -eq 2 ]; then printf 'ok   %-22s exit 2\n' list-empty-nonconforming
else fails=$((fails + 1)); printf 'FAIL %-22s\n' list-empty-nonconforming; fi

ran=$((ran + 1))
: > "$TMP/prov.log"
cat > "$TMP/flaky" <<FLAKY
#!/bin/sh
echo "\$@" >> "$TMP/prov.log"
case "\$1" in
  wait) exit 3 ;;
  view) n=\$(grep -c '^view' "$TMP/prov.log")
        if [ "\$n" -eq 2 ]; then exit 4
        elif [ "\$n" -lt 4 ]; then cat "$TMP/pending-checks.json"
        else cat "$TMP/clean-approved.json"; fi ;;
  *) exit 2 ;;
esac
FLAKY
chmod +x "$TMP/flaky"
out=$(PR_WATCH_PROVIDER="$TMP/flaky" PR_WATCH_INTERVAL=1 PR_WATCH_TIMEOUT=30 sh "$BIN" 42 --wait 2>&1); rc=$?
if [ "$rc" -eq 0 ] && [ "$(grep -c '^view' "$TMP/prov.log")" -ge 4 ]
then printf 'ok   %-22s polled past the hiccup\n' wait-survives-hiccup
else fails=$((fails + 1)); printf 'FAIL %-22s exit %s, views %s\n' wait-survives-hiccup "$rc" "$(grep -c '^view' "$TMP/prov.log")"; fi

ran=$((ran + 1))
h=$(sh "$BIN" --help 2>&1)
if printf '%s' "$h" | grep -q PR_WATCH_PROVIDER && printf '%s' "$h" | grep -q 'wait <id>'
then printf 'ok   %-22s names the provider verbs\n' help-covers-provider
else fails=$((fails + 1)); printf 'FAIL %-22s help was truncated\n' help-covers-provider; fi

# Past intmax `[ -gt ]` errors instead of answering false, so the cap must not rely on it alone.
ran=$((ran + 1))
mkprov clean-approved
out=$(PR_WATCH_TIMEOUT=99999999999999999999 PR_WATCH_PROVIDER="$TMP/prov" sh "$BIN" 42 --wait 2>&1); rc=$?
if [ "$rc" -eq 2 ] && printf '%s' "$out" | grep -qE 'larger than a week|too large to compare' \
   && ! printf '%s' "$out" | grep -qi 'illegal number'
then printf 'ok   %-22s exit 2, no [ error\n' timeout-past-intmax
else fails=$((fails + 1)); printf 'FAIL %-22s exit %s: %s\n' timeout-past-intmax "$rc" "$out"; fi

ran=$((ran + 1))
PR_WATCH_TIMEOUT=604801 PR_WATCH_PROVIDER="$TMP/prov" sh "$BIN" 42 >/dev/null 2>&1
if [ $? -eq 2 ]; then printf 'ok   %-22s exit 2\n' timeout-over-a-week
else fails=$((fails + 1)); printf 'FAIL %-22s\n' timeout-over-a-week; fi
ran=$((ran + 1))
PR_WATCH_TIMEOUT=604800 PR_WATCH_PROVIDER="$TMP/prov" sh "$BIN" 42 >/dev/null 2>&1
if [ $? -eq 0 ]; then printf 'ok   %-22s accepted\n' timeout-exactly-a-week
else fails=$((fails + 1)); printf 'FAIL %-22s\n' timeout-exactly-a-week; fi

# A length guard counts characters, so zero padding must not read as too large.
ran=$((ran + 1))
out=$(PR_WATCH_TIMEOUT=0000001 PR_WATCH_PROVIDER="$TMP/prov" sh "$BIN" 42 2>&1); rc=$?
if [ "$rc" -eq 0 ]; then printf 'ok   %-22s accepted\n' timeout-zero-padded
else fails=$((fails + 1)); printf 'FAIL %-22s exit %s: %s\n' timeout-zero-padded "$rc" "$out"; fi

# A provider's list is untrusted, and an unquoted `*` would glob-expand.
ran=$((ran + 1))
cat > "$TMP/globprov" <<GLOB
#!/bin/sh
case "\$1" in list) printf '*\\n' ;; view) cat "$TMP/clean-approved.json" ;; *) exit 2 ;; esac
GLOB
chmod +x "$TMP/globprov"
out=$(cd "$TMP" && PR_WATCH_PROVIDER="$TMP/globprov" sh "$BIN" --all 2>&1); rc=$?
if [ "$rc" -eq 2 ] && [ "$(printf '%s' "$out" | grep -c 'state OPEN')" -eq 0 ]
then printf 'ok   %-22s exit 2, nothing iterated\n' list-glob-rejected
else fails=$((fails + 1)); printf 'FAIL %-22s exit %s, %s blocks\n' list-glob-rejected "$rc" "$(printf '%s' "$out" | grep -c 'state OPEN')"; fi

ran=$((ran + 1))
cat > "$TMP/errprov" <<ERRP
#!/bin/sh
case "\$1" in list) echo "error: token expired" ;; *) exit 2 ;; esac
ERRP
chmod +x "$TMP/errprov"
# Exit 2 alone would also come from fetching the words as ids, so check the message.
out=$(PR_WATCH_PROVIDER="$TMP/errprov" sh "$BIN" --all 2>&1); rc=$?
if [ "$rc" -eq 2 ] && printf '%s' "$out" | grep -q 'must print ids as digits' \
   && ! printf '%s' "$out" | grep -q 'could not read'
then printf 'ok   %-22s exit 2, names the cause\n' list-prose-rejected
else fails=$((fails + 1)); printf 'FAIL %-22s exit %s: %s\n' list-prose-rejected "$rc" "$out"; fi

# An unattended run's stdin may stay open forever, so a provider that prompts must not hang it.
ran=$((ran + 1))
cat > "$TMP/stdinprov" <<STDIN
#!/bin/sh
case "\$1" in list) exit 0 ;; view) cat "$TMP/clean-approved.json" ;; *) read x; exit 0 ;; esac
STDIN
chmod +x "$TMP/stdinprov"
mkfifo "$TMP/fifo" 2>/dev/null || :
( sleep 20 > "$TMP/fifo" & ) 2>/dev/null
timeout 5 sh -c "PR_WATCH_PROVIDER='$TMP/stdinprov' sh '$BIN' --all" < "$TMP/fifo" >/dev/null 2>&1
rc=$?
if [ "$rc" -ne 124 ]; then printf 'ok   %-22s did not hang (exit %s)\n' provider-reads-stdin "$rc"
else fails=$((fails + 1)); printf 'FAIL %-22s hung until killed\n' provider-reads-stdin; fi

# The reference mark is the provider's, since GitLab writes a merge request as !123.
ran=$((ran + 1))
: > "$TMP/prov.log"; mkprov clean-approved
out=$(PR_WATCH_PROVIDER="$TMP/prov" sh "$BIN" 42 2>&1)
case "$out" in
  "!42 "*) printf 'ok   %-22s uses the provider glyph\n' glyph-from-provider ;;
  *) fails=$((fails + 1)); printf 'FAIL %-22s first line: %s\n' glyph-from-provider "$(printf '%s' "$out" | head -1)" ;;
esac

ran=$((ran + 1))
cat > "$TMP/nomark" <<NOMARK
#!/bin/sh
case "\$1" in view) cat "$TMP/clean-approved.json" ;; *) exit 2 ;; esac
NOMARK
chmod +x "$TMP/nomark"
out=$(PR_WATCH_PROVIDER="$TMP/nomark" sh "$BIN" 42 2>&1)
case "$out" in
  "#42 "*) printf 'ok   %-22s defaults to #\n' glyph-default ;;
  *) fails=$((fails + 1)); printf 'FAIL %-22s first line: %s\n' glyph-default "$(printf '%s' "$out" | head -1)" ;;
esac

# A mark that is not exactly one character falls back to #.
ran=$((ran + 1))
cat > "$TMP/chattymark" <<CHATTY
#!/bin/sh
case "\$1" in
  view) cat "$TMP/clean-approved.json" ;;
  mark) echo "error: unknown subcommand 'mark'" ;;
  *) exit 2 ;;
esac
CHATTY
chmod +x "$TMP/chattymark"
out=$(PR_WATCH_PROVIDER="$TMP/chattymark" sh "$BIN" 42 2>&1)
case "$out" in
  "#42 "*) printf 'ok   %-22s a multi-character mark is ignored\n' glyph-chatty ;;
  *) fails=$((fails + 1)); printf 'FAIL %-22s first line: %s\n' glyph-chatty "$(printf '%s' "$out" | head -1)" ;;
esac

ran=$((ran + 1))
out=$(PR_WATCH_JSON="$TMP/clean-approved.json" sh "$BIN" 2>&1)
case "$out" in
  "#42 "*) printf 'ok   %-22s the fixture path still uses #\n' glyph-gh ;;
  *) fails=$((fails + 1)); printf 'FAIL %-22s first line: %s\n' glyph-gh "$(printf '%s' "$out" | head -1)" ;;
esac

ran=$((ran + 1))
: > "$TMP/prov.log"; mkprov clean-approved
PR_WATCH_PROVIDER="$TMP/prov" sh "$BIN" --all --wait >/dev/null 2>&1
rc=$?
if [ "$rc" -eq 2 ] && ! grep -q '^view' "$TMP/prov.log"
then printf 'ok   %-22s exit 2, nothing fetched\n' all-wait-rejected
else fails=$((fails + 1)); printf 'FAIL %-22s exit %s, log: %s\n' all-wait-rejected "$rc" "$(tr '\n' ' ' < "$TMP/prov.log")"; fi

ran=$((ran + 1))
out=$(PR_WATCH_PROVIDER="$TMP/prov" sh "$BIN" --all --wait 2>&1)
case "$out" in
  *"cannot be combined"*) printf 'ok   %-22s says why\n' all-wait-message ;;
  *) fails=$((fails + 1)); printf 'FAIL %-22s out: %s\n' all-wait-message "$out" ;;
esac

# Without a repo, gh infers one from the cwd, which can be the wrong repository.
ran=$((ran + 1))
mkdir -p "$TMP/bin"
: > "$TMP/gh.log"
cat > "$TMP/bin/gh" <<GHF
#!/bin/sh
printf '%s\n' "\$*" >> "$TMP/gh.log"
case "\$2" in
  list) printf '42\\n' ;;
  *)    cat "$TMP/clean-approved.json" ;;
esac
GHF
chmod +x "$TMP/bin/gh"
PATH="$TMP/bin:$PATH" PR_WATCH_REPO=owner/target sh "$BIN" 42 >/dev/null 2>&1
if grep -q -- '--repo owner/target' "$TMP/gh.log"
then printf 'ok   %-22s reaches gh\n' repo-env
else fails=$((fails + 1)); printf 'FAIL %-22s log: %s\n' repo-env "$(head -1 "$TMP/gh.log")"; fi

ran=$((ran + 1))
: > "$TMP/gh.log"
PATH="$TMP/bin:$PATH" PR_WATCH_REPO=owner/target sh "$BIN" --repo owner/flag 42 >/dev/null 2>&1
if grep -q -- '--repo owner/flag' "$TMP/gh.log"
then printf 'ok   %-22s the flag wins\n' repo-flag
else fails=$((fails + 1)); printf 'FAIL %-22s log: %s\n' repo-flag "$(head -1 "$TMP/gh.log")"; fi

ran=$((ran + 1))
: > "$TMP/gh.log"
PATH="$TMP/bin:$PATH" PR_WATCH_REPO=owner/target sh "$BIN" --all >/dev/null 2>&1
if [ "$(grep -c -- '--repo owner/target' "$TMP/gh.log")" -ge 2 ]
then printf 'ok   %-22s list and view both carry it\n' repo-all
else fails=$((fails + 1)); printf 'FAIL %-22s log: %s\n' repo-all "$(tr '\n' ';' < "$TMP/gh.log")"; fi

ran=$((ran + 1))
: > "$TMP/gh.log"
PATH="$TMP/bin:$PATH" sh "$BIN" 42 >/dev/null 2>&1
if grep -q -- '--repo' "$TMP/gh.log"
then fails=$((fails + 1)); printf 'FAIL %-22s gained a --repo\n' repo-unset
else printf 'ok   %-22s cwd inference untouched\n' repo-unset; fi

# Providers get the repository through the environment, so no verb gains an argument.
ran=$((ran + 1))
: > "$TMP/prov.log"
cat > "$TMP/repoprov" <<RP
#!/bin/sh
printf '%s repo=%s\n' "\$*" "\${PR_WATCH_REPO:-none}" >> "$TMP/prov.log"
case "\$1" in view) cat "$TMP/clean-approved.json" ;; *) exit 2 ;; esac
RP
chmod +x "$TMP/repoprov"
# Unset here, so the provider can only see it if pr-watch exports it.
( unset PR_WATCH_REPO
  PR_WATCH_PROVIDER="$TMP/repoprov" sh "$BIN" --repo owner/target 42 >/dev/null 2>&1 )
if grep -q 'repo=owner/target' "$TMP/prov.log"
then printf 'ok   %-22s the provider is told too\n' repo-provider
else fails=$((fails + 1)); printf 'FAIL %-22s log: %s\n' repo-provider "$(head -1 "$TMP/prov.log")"; fi

# thr <name> <want-exit> <glob in output> <reviewThreads|ABSENT> [bots] [mergeStateStatus] [review]
thr() {
  ran=$((ran + 1))
  if [ "$4" = ABSENT ]; then rt=''; else rt=",\"reviewThreads\":$4"; fi
  printf '{"number":42,"title":"t","isDraft":false,"state":"OPEN","mergeable":"MERGEABLE","mergeStateStatus":"%s","reviewDecision":%s,"statusCheckRollup":[]%s}\n' \
    "${6:-CLEAN}" "${7:-null}" "$rt" > "$TMP/$1.json"
  out=$(PR_WATCH_BOTS="${5:-}" PR_WATCH_JSON="$TMP/$1.json" sh "$BIN" 2>&1); rc=$?
  case "$rc:$out" in
    "$2:"*$3*) printf 'ok   %-22s exit %s\n' "$1" "$rc" ;;
    *) fails=$((fails + 1)); printf 'FAIL %-22s exit %s, wanted %s and "%s"\n' "$1" "$rc" "$2" "$3"
       printf '%s\n' "$out" | sed 's/^/       | /' ;;
  esac
}
t() { printf '{"isResolved":%s,"path":%s,"comments":[%s]}' "$1" "$2" "$3"; }
MK='{"author":"agent","isBot":false,"body":"🤖\n\nThe retry has no backoff."}'
MK2='{"author":"agent","isBot":false,"body":"🤖\n\nFixed in abc1234."}'
FLAG='{"author":"agent","isBot":false,"body":"🤖\n\nThis contradicts a recorded decision.\nneeds-human: keep the retry?"}'
HU='{"author":"alice","isBot":false,"body":"Why not reuse the helper?"}'
BOT='{"author":"reviewer","isBot":true,"body":"Possible nil dereference."}'
BOTFLAG='{"author":"reviewer","isBot":true,"body":"needs-human: unsure"}'
LISTED='{"author":"ci-reviewer","isBot":false,"body":"Unused variable."}'

thr thr-none           0 'READY TO MERGE — every gate passed' '[]'
thr thr-absent         0 'READY FOR REVIEW — every gate passed; threads not checked' ABSENT
thr thr-null           0 'READY FOR REVIEW — every gate passed; threads not checked' null
thr thr-absent-hooks   0 'READY FOR REVIEW — green; a pre-receive hook still runs on merge; threads not checked' ABSENT '' HAS_HOOKS '"APPROVED"'
thr thr-resolved       0 'READY TO MERGE' "[$(t true '"a.sh"' "$MK")]"
thr thr-marked-open    1 'NOT READY — unresolved bot thread(s); fix, reply with the fixing commit, then resolve:*a.sh: The retry has no backoff.' \
  "[$(t false '"a.sh"' "$MK,$MK2")]"
thr thr-no-path        1 'NOT READY*conversation: The retry' "[$(t false null "$MK")]"
thr thr-bot-typename   1 'NOT READY*b.go: Possible nil dereference.' "[$(t false '"b.go"' "$BOT")]"
thr thr-listed-bot     1 'NOT READY*c.py: Unused variable.' "[$(t false '"c.py"' "$LISTED")]" 'x, ci-reviewer'
thr thr-unlisted       0 'READY FOR REVIEW — every gate passed; open thread(s) for a person:*c.py: Unused variable.' \
  "[$(t false '"c.py"' "$LISTED")]"
thr thr-human          0 'READY FOR REVIEW*a.sh: The retry' "[$(t false '"a.sh"' "$MK,$HU,$MK2")]"
thr thr-flagged        0 'READY FOR REVIEW*a.sh: The retry' "[$(t false '"a.sh"' "$MK,$FLAG")]"
thr thr-flag-not-last  1 'NOT READY*a.sh' "[$(t false '"a.sh"' "$FLAG,$MK2")]"
thr thr-flag-unmarked  1 'NOT READY*b.go' "[$(t false '"b.go"' "$BOT,$BOTFLAG")]"
thr thr-flag-and-fix   1 'NOT READY*c.py' "[$(t false '"a.sh"' "$MK,$FLAG"),$(t false '"c.py"' "$LISTED")]" ci-reviewer
thr thr-flag-and-human 0 'READY FOR REVIEW*a.sh*d.md' "[$(t false '"a.sh"' "$MK,$FLAG"),$(t false '"d.md"' "$HU")]"
thr thr-blocked-human  0 'blocked only on a required review; open thread(s) for a person:*d.md' \
  "[$(t false '"d.md"' "$HU")]" '' BLOCKED '"REVIEW_REQUIRED"'
thr thr-malformed      2 'could not parse the review threads' '["oops"]'

ran=$((ran + 1))
out=$(PR_WATCH_JSON="$TMP/thr-marked-open.json" sh "$BIN" --all 2>&1); rc=$?
case "$rc:$out" in
  1:*"NOT READY"*a.sh*) printf 'ok   %-22s exit 1\n' thr-all ;;
  *) fails=$((fails + 1)); printf 'FAIL %-22s exit %s: %s\n' thr-all "$rc" "$out" ;;
esac

mkdir -p "$TMP/ghq"
cat > "$TMP/ghq/gh" <<GHQ
#!/bin/sh
printf '%s\n' "\$*" >> "$TMP/ghq.log"
case "\$1 \$2" in
  "pr view") cat "$TMP/ghq-view.json" ;;
  "api graphql") [ -f "$TMP/ghq-pages.json" ] || exit 1; cat "$TMP/ghq-pages.json" ;;
  *) exit 2 ;;
esac
GHQ
chmod +x "$TMP/ghq/gh"
jq -c '. + {url: "https://github.com/owner/repo/pull/42"} | del(.reviewThreads)' "$TMP/clean-approved.json" > "$TMP/ghq-view.json"
page() { # <hasNextPage> <thread nodes>
  printf '{"data":{"repository":{"pullRequest":{"reviewThreads":{"pageInfo":{"hasNextPage":%s,"endCursor":"c"},"nodes":%s}}}}}\n' "$1" "$2"
}
ghq() { # <name> <want-exit> <glob>
  ran=$((ran + 1)); : > "$TMP/ghq.log"
  out=$(PATH="$TMP/ghq:$PATH" sh "$BIN" 42 2>&1); rc=$?
  case "$rc:$out" in
    "$2:"*$3*) printf 'ok   %-22s exit %s\n' "$1" "$rc" ;;
    *) fails=$((fails + 1)); printf 'FAIL %-22s exit %s, wanted %s and "%s"\n' "$1" "$rc" "$2" "$3"
       printf '%s\n' "$out" | sed 's/^/       | /' ;;
  esac
}
RESOLVED='[{"isResolved":true,"path":"a.sh","comments":{"nodes":[{"author":{"login":"alice","__typename":"User"},"body":"ok"}]}}]'
{ page true "$RESOLVED"
  page false '[{"isResolved":false,"path":"b.go","comments":{"nodes":[{"author":{"login":"reviewer","__typename":"Bot"},"body":"Possible nil dereference."}]}}]'
} > "$TMP/ghq-pages.json"
ghq gh-threads-page2-bot 1 'NOT READY*b.go: Possible nil dereference.'
ran=$((ran + 1))
if grep -q 'api graphql --paginate -f owner=owner -f name=repo -F number=42' "$TMP/ghq.log"
then printf 'ok   %-22s owner, name, number from the PR url\n' gh-threads-args
else fails=$((fails + 1)); printf 'FAIL %-22s log: %s\n' gh-threads-args "$(tr '\n' ';' < "$TMP/ghq.log")"; fi

page false "$RESOLVED" > "$TMP/ghq-pages.json"
ghq gh-threads-resolved 0 'READY TO MERGE'
printf '{"data":{"repository":null}}\n' > "$TMP/ghq-pages.json"
ghq gh-threads-missing 2 'could not read the review threads'
rm -f "$TMP/ghq-pages.json"
ghq gh-threads-api-fails 2 'could not read the review threads'

ran=$((ran + 1))
sh "$BIN" --nonsense >/dev/null 2>&1
if [ $? -eq 2 ]; then printf 'ok   %-22s exit 2\n' unknown-option
else fails=$((fails + 1)); printf 'FAIL %-22s did not reject\n' unknown-option; fi

echo "---"
if [ "$fails" -eq 0 ]; then echo "$ran passed"; else echo "$fails of $ran failed"; fi
exit $([ "$fails" -eq 0 ] && echo 0 || echo 1)
