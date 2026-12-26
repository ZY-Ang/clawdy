#!/bin/sh
# backlog-watch against a fake gh.
#
# sh plugins/pm/tests/watch.test.sh

set -u
HERE=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
BIN=$HERE/../bin
TMP=${TMPDIR:-/tmp}/watch-test.$$
mkdir -p "$TMP/bin"
trap 'rm -rf "$TMP"' EXIT INT TERM

. "$HERE/lib/gh-free.sh"
PATH=$(gh_free_path "$TMP/nogh"); export PATH

fails=0 ran=0
ok()  { ran=$((ran+1)); printf 'ok   %s\n' "$1"; }
bad() { ran=$((ran+1)); fails=$((fails+1)); printf 'FAIL %s\n' "$1"
        [ -n "${2:-}" ] && printf '       %s\n' "$2"; return 0; }

# The provider lists only open issues, so a close shows as a disappearance.
ISSUES=$TMP/issues.json
cat > "$TMP/bin/gh" <<EOF
#!/bin/sh
case "\$1 \$2" in
  "issue list") case "\$*" in *"--repo o/n"*) cat "$ISSUES" ;; *) exit 1 ;; esac ;;
  *) : ;;
esac
exit 0
EOF
chmod +x "$TMP/bin/gh"
printf '[{"number":42,"updatedAt":"2026-01-01T00:00:00Z","title":"A thing"}]\n' > "$ISSUES"

watch() { PATH="$TMP/bin:$PATH" PM_ASSUME_DEPS=1 sh "$BIN/backlog-watch" \
            --repo o/n --state "$1" --interval 1 --max-wait 2 2>&1; }

# The first run must emit nothing, or each re-arm replays the backlog.
S=$TMP/s1
out=$(watch "$S")
case "$out" in *EVENT*) bad "a first run emits nothing" "$out" ;;
               *) ok "a first run emits nothing" ;; esac
case "$out" in *"quiet, re-arm"*) ok "and says to re-arm" ;;
               *) bad "and says to re-arm" "$out" ;; esac
[ -s "$S/seen" ] && ok "but it does record what it saw" \
                || bad "but it does record what it saw" "state is empty"

out=$(watch "$S")
case "$out" in *EVENT*) bad "nothing changed, nothing emitted" "$out" ;;
               *) ok "nothing changed, nothing emitted" ;; esac

printf '[{"number":42,"updatedAt":"2026-01-01T00:00:00Z","title":"A thing"},{"number":43,"updatedAt":"2026-01-02T00:00:00Z","title":"Brand new"}]\n' > "$ISSUES"
out=$(watch "$S")
case "$out" in *"issue#43 NEW"*) ok "a new issue is reported as NEW" ;;
               *) bad "a new issue is reported as NEW" "$out" ;; esac
case "$out" in *"Brand new"*) ok "and names it, so the turn need not go and look" ;;
               *) bad "and names it" "$out" ;; esac
# The fake answers only --repo o/n, and bin/ is not on PATH.
case "$out" in *"could not list"*) bad "the queue uses the sibling backlog-queue and --repo" "$out" ;;
               *"--- queue ---"*"Brand new"*) ok "the queue uses the sibling backlog-queue and --repo" ;;
               *) bad "the queue uses the sibling backlog-queue and --repo" "$out" ;; esac

printf '[{"number":42,"updatedAt":"2026-06-06T00:00:00Z","title":"A thing"},{"number":43,"updatedAt":"2026-01-02T00:00:00Z","title":"Brand new"}]\n' > "$ISSUES"
out=$(watch "$S")
case "$out" in
  *"issue#42 NEW"*) bad "a known issue that moved is not NEW" "$out" ;;
  *"issue#42 updated"*) ok "a known issue that moved is reported as updated" ;;
  *) bad "a known issue that moved is reported as updated" "$out" ;;
esac

printf '[{"number":43,"updatedAt":"2026-01-02T00:00:00Z","title":"Brand new"}]\n' > "$ISSUES"
out=$(watch "$S")
case "$out" in *"issue#42 closed or no longer listed"*) ok "a close wakes the loop" ;;
               *) bad "a close wakes the loop" "$out" ;; esac

# An unreachable backend must not look like a quiet backlog.
printf '#!/bin/sh\nexit 1\n' > "$TMP/bin/gh"; chmod +x "$TMP/bin/gh"
rc=$(watch "$TMP/dead" >/dev/null 2>&1; echo $?)
[ "$rc" -eq 2 ] && ok "an unreachable backend exits 2, not 0" \
                || bad "an unreachable backend exits 2, not 0" "exit $rc"
cat > "$TMP/bin/gh" <<EOF
#!/bin/sh
case "\$1 \$2" in
  "issue list") case "\$*" in *"--repo o/n"*) cat "$ISSUES" ;; *) exit 1 ;; esac ;;
  *) : ;;
esac
exit 0
EOF
chmod +x "$TMP/bin/gh"

# Each watcher needs its own state.
S2=$TMP/s2
out=$(watch "$S2")
case "$out" in *EVENT*) bad "a fresh state seeds rather than replaying" "$out" ;;
               *) ok "a fresh state seeds rather than replaying" ;; esac

rc=$(PATH="$TMP/bin:$PATH" sh "$BIN/backlog-watch" --nonsense >/dev/null 2>&1; echo $?)
[ "$rc" -eq 2 ] && ok "an unknown option exits 2" || bad "an unknown option exits 2" "exit $rc"

# Both outcomes exit 0, meaning re-arm.
rc=$(watch "$S" >/dev/null 2>&1; echo $?)
[ "$rc" -eq 0 ] && ok "a quiet expiry still exits 0" || bad "a quiet expiry still exits 0" "exit $rc"
printf '[{"number":99,"updatedAt":"2026-09-09T00:00:00Z","title":"Another"}]\n' > "$ISSUES"
rc=$(watch "$S" >/dev/null 2>&1; echo $?)
[ "$rc" -eq 0 ] && ok "and so does an event" || bad "and so does an event" "exit $rc"

echo "---"
if [ "$fails" -eq 0 ]; then echo "$ran passed"; else echo "$fails of $ran failed"; fi
exit $([ "$fails" -eq 0 ] && echo 0 || echo 1)
