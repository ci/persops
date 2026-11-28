# Print every project directory, one per line: each directory under ~/p holding .git or
# .jj, plus each entry in ~/ctf. The search roots and exclusions are `tms`'s. Shared by
# herdr's prefix+f picker (project-picker.sh) and Rex's (modules/rex/init.lua).
excludes=(
  node_modules .venv target .elixir_ls _build deps dist assets public vendor .sass-cache
  wp-content tmp cache .next .vinxi .output .react-router .expo opensrc .context
)
exclude_args=()
for dir in "${excludes[@]}"; do
  exclude_args+=(--exclude "$dir")
done

{
  # .git may be a file (worktrees), so match both types and prune at the marker.
  if [ -d "$HOME/p" ]; then
    fd --hidden --no-ignore --prune --max-depth 6 --type d --type f \
      "${exclude_args[@]}" '^\.(git|jj)$' "$HOME/p" --exec dirname '{}'
  fi
  if [ -d "$HOME/ctf" ]; then
    fd --max-depth 1 --type d . "$HOME/ctf" --exec echo '{}'
  fi
} | sort -u
