# Choose and load the backend.
#   PM_PROVIDER=github (default)   which backend
#   PM_REPO=owner/name             default for --repo; else the backend infers it from cwd
# The caller must set PM_LIB to the lib directory.
# pm_load_provider returns 2 on a bad, missing or incomplete provider.

pm_load_provider() {
  _name=${PM_PROVIDER:-github}

  # The name becomes a filename, so reject slashes, spaces and leading dots.
  case "$_name" in
    ''|*/*|*' '*|.*)
      echo "pm: PM_PROVIDER='$_name' is not a provider name" >&2
      return 2 ;;
  esac

  _file=$PM_LIB/provider-$_name.sh
  if [ ! -r "$_file" ]; then
    echo "pm: no provider '$_name' -- expected $(basename "$_file") in $PM_LIB" >&2
    echo "pm: available:$(for f in "$PM_LIB"/provider-*.sh; do
                            [ -r "$f" ] || continue
                            b=${f##*/provider-}; printf ' %s' "${b%.sh}"
                          done)" >&2
    return 2
  fi

  # shellcheck disable=SC1090
  . "$_file"

  # Fail here rather than later with a confusing missing function.
  for _fn in provider_name provider_available; do
    command -v "$_fn" >/dev/null 2>&1 || {
      echo "pm: provider '$_name' does not define $_fn -- see lib/PROVIDERS.md" >&2
      return 2
    }
  done
  return 0
}
