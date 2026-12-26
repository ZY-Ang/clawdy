# The dependency graph, sourced by backlog-queue and backlog-triage.
# BACKLOG_DEPS_JSON=<file> supplies the edges, for tests:
#   [ {"number": 12, "blockedBy": [7, 9]}, {"number": 7, "blockedBy": []} ]

# deps_normalise <issues-json> -> [{number, blockedBy:[number]}] on stdout
# BACKLOG_DEPS_JSON replaces the issue edges rather than merging, so a test states the whole graph.
deps_normalise() {
  _issues=$1
  if [ -n "${BACKLOG_DEPS_JSON:-}" ]; then
    [ -r "$BACKLOG_DEPS_JSON" ] || return 1
    jq -e '
      def edge: if type == "object" then .number else . end;
      if type != "array" then error("deps must be an array") else . end
      | map({ number: (.number | tonumber),
              blockedBy: [ (.blockedBy // [])[] | edge | tonumber ] })
    ' "$BACKLOG_DEPS_JSON" 2>/dev/null
    return
  fi
  printf '%s' "$_issues" | jq -e '
    # blockedBy may be an array or a {"nodes": [...]} wrapper, of objects or bare numbers.
    # jq cannot index a number, so check the type.
    # No apostrophes in this single-quoted jq program.
    def edge: if type == "object" then .number else . end;
    map({ number: .number,
          blockedBy: [ (.blockedBy
                        | if type == "object" then (.nodes // []) else (. // []) end)[]?
                       | edge ] })
  ' 2>/dev/null
}

# deps_cycles <normalised-deps> -> one cycle per line, as "12 -> 7 -> 12"
# The search is iterative and tracks visited nodes so a cyclic graph terminates.
deps_cycles() {
  printf '%s' "$1" | jq -r '
    . as $g
    | (reduce $g[] as $n ({}; .[$n.number | tostring] = $n.blockedBy)) as $adj
    | [ $g[].number ]
    | map(
        . as $start
        | { stack: [[$start, [$start]]], seen: {}, found: null }
        | until(
            .found != null or (.stack | length) == 0;
            (.stack[-1]) as $top
            | .stack |= .[0:-1]
            | $top[0] as $node | $top[1] as $path
            | ($adj[$node | tostring] // []) as $next
            | if ($next | index($start)) then
                .found = (($path + [$start]) | map(tostring) | join(" -> "))
              else
                .stack += [ $next[] as $m
                            | select((.seen[$m | tostring] // false) | not)
                            | [$m, $path + [$m]] ]
                | .seen[$node | tostring] = true
              end
          )
        | .found
      )
    | map(select(. != null))
    # Every member of a loop finds it, so dedup on its unique members.
    # No apostrophes in this single-quoted jq program.
    | map({ key: (split(" -> ") | map(tonumber) | unique | map(tostring) | join(",")), val: . })
    | group_by(.key) | map(.[0].val)
    | .[]
  ' 2>/dev/null
}
