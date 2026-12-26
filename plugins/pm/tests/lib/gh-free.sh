# A PATH with everything on it except gh.
# Build a symlink farm of PATH without any gh, so suites run on machines that have it.
#
# Usage:
#   . "$HERE/lib/gh-free.sh"
#   PATH=$(gh_free_path "$TMP/nogh"); export PATH
#
# A farm is needed because dropping the directories that hold gh would drop coreutils too.
gh_free_path() {
  _farm=${1:?gh_free_path needs a directory}
  mkdir -p "$_farm" || return 1
  _oifs=$IFS; IFS=:
  for _d in $PATH; do
    [ -d "$_d" ] || continue
    for _f in "$_d"/*; do
      [ -f "$_f" ] || continue
      _b=${_f##*/}
      [ "$_b" = gh ] && continue
      [ -e "$_farm/$_b" ] && continue
      ln -s "$_f" "$_farm/$_b" 2>/dev/null || :
    done
  done
  IFS=$_oifs
  printf '%s' "$_farm"
}
