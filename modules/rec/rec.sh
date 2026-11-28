# rec [NAME] [-- COMMAND...]: record a terminal session with asciinema to
# $REC_DIR/NAME/<timestamp>.cast (REC_DIR defaults to ~/rec). Without a command
# it records a new $SHELL; `exit` stops the recording. Recordings stay private
# (0700 dirs, 0600 files): they hold everything shown on screen. rec never
# uploads them; the host's backups (restic, Time Machine) include them.
#
# Inside a Rex pane, the pane's label reads "R" while it records, and the
# recorded shell has ASCIINEMA_REC=1 (the starship prompt shows a red R). The
# name only goes into the file path, so it stays off screen. Fish in the
# recording keeps its own history per name, so autosuggestions never show one
# name's commands in another recording or in everyday shells.

# modules/rec.nix sets these to store paths; plain names for running it by hand.
: "${asciinema_bin:=asciinema}" "${jq_bin:=jq}"

usage() {
  cat <<'USAGE'
usage: rec [NAME | --rex] [-- COMMAND...]
  Records to ${REC_DIR:-~/rec}/NAME/<timestamp>.cast (NAME defaults to "adhoc";
  "/" groups, as in customer/host). Without COMMAND it records a new copy of
  the shell rec was started from. --rex reads NAME from the marker Rex's
  record actions leave in ~/rec/.rex, so it never shows on screen.
  Play back with `asciinema play -i 2 FILE`; for text to search, run
  `asciinema convert -f txt FILE OUT.txt`. Setup and Rex/ssh: docs/rec.md.
USAGE
}

case "${1:-}" in
-h | --help)
  usage
  exit 0
  ;;
esac
name=""
rex=""
if [ "${1:-}" = --rex ]; then
  rex=1
  shift
elif [ $# -gt 0 ] && [ "$1" != "--" ]; then
  name=$1
  shift
fi
[ "${1:-}" != "--" ] || shift

# Mark the Rex pane while it records, then put its label back.
label=""
# shellcheck disable=SC2016 # jq programs, single-quoted on purpose
relabel() {
  rex api call -s "$REX_SESSION" session.set_block_label \
    "$("$jq_bin" -nc --arg b "$REX_BLOCK" --arg l "$1" '{block_id: $b, label: $l}')" >/dev/null 2>&1 || true
}

# Under --rex, rec.fish has exec'd rec in place of the pane's shell, so a
# recording that can't start falls back to running the command unrecorded
# instead of closing the pane.
fallback=("$@")
fail() {
  echo "rec: $1" >&2
  if [ -n "$rex" ] && [ ${#fallback[@]} -gt 0 ]; then
    echo "rec: this pane is not being recorded" >&2
    [ -z "$label" ] || relabel "$label"
    trap - EXIT
    unset ASCIINEMA_REC REC_NAME REC_FILE fish_history
    exec "${fallback[@]}"
  fi
  exit 1
}

if [ -n "$rex" ]; then
  # The pane's own marker (record, used once) wins over the session's
  # (record_session, kept for every pane opened in the session).
  marks="$HOME/rec/.rex"
  block=${REX_BLOCK:-}
  session=${REX_SESSION:-}
  if [ -n "$block" ] && [ -r "$marks/${block//:/_}" ]; then
    read_ok=0
    name=$(head -n 1 "$marks/${block//:/_}" 2>/dev/null) || read_ok=1
    # Gone either way, so the plain fish a failure falls back to doesn't retry.
    rm -f "$marks/${block//:/_}"
    [ "$read_ok" = 0 ] || fail "recording was stopped"
  elif [ -n "$session" ] && [ -r "$marks/${session//:/_}" ]; then
    name=$(head -n 1 "$marks/${session//:/_}" 2>/dev/null) || fail "recording was stopped"
  else
    fail "no recording name set for this Rex pane"
  fi
  [ -n "$name" ] || fail "no recording name set for this Rex pane"
fi

# Already recording, or started from a background job (asciinema would
# fight the shell for the terminal): run the command as it is.
if [ -n "${ASCIINEMA_REC:-}${ASCIINEMA_SESSION:-}" ]; then
  skip="this terminal is already recording"
elif [ "$(ps -o tpgid= -p $$ 2>/dev/null | tr -d ' ')" != "$(ps -o pgid= -p $$ 2>/dev/null | tr -d ' ')" ]; then
  skip="not recording a background job"
else
  skip=""
fi
if [ -n "$skip" ]; then
  echo "rec: $skip" >&2
  if [ $# -gt 0 ]; then
    exec "$@"
  fi
  exit 1
fi

# Keep each path component to a safe set, so a name can't escape REC_DIR.
safe=""
IFS=/ read -r -a parts <<<"$name"
for part in "${parts[@]}"; do
  part=$(printf '%s' "$part" | tr -c 'A-Za-z0-9._@+-' '-' | sed 's/^[.-]*//')
  [ -z "$part" ] || safe="${safe:+$safe/}$part"
done
name=${safe:-adhoc}

# Directories rec creates are 0700 and recordings 0600; the recorded command
# keeps the caller's umask, and an existing REC_DIR keeps its mode.
root=${REC_DIR:-$HOME/rec}
# mkdir's own error would print the path, and with it the name.
if ! (umask 077 && mkdir -p "$root/$name") 2>/dev/null || [ ! -w "$root/$name" ]; then
  fail "can't write to the recording directory"
fi
# Claim the file with noclobber, so panes starting in the same second never
# share one; asciinema then writes into the claimed (empty) file.
stamp=$(date +%Y%m%d-%H%M%S)
file="$root/$name/$stamp.cast"
n=1
until (umask 077 && set -C && : >"$file") 2>/dev/null; do
  n=$((n + 1))
  file="$root/$name/$stamp-$n.cast"
  if [ "$n" -gt 100 ]; then
    fail "can't create a recording file"
  fi
done

# asciinema runs the command through sh -c, so quote each argument for sh.
quote() {
  local q="'\\''"
  printf "'%s'" "${1//\'/$q}"
}
# Without a command, record the shell rec was typed in ($SHELL can be the
# login shell rather than the one Rex starts).
if [ $# -eq 0 ]; then
  parent=$(ps -o comm= -p "$PPID" 2>/dev/null || true)
  parent=${parent##*/}
  parent=${parent#-}
  case "$parent" in
  fish | bash | zsh) set -- "$(command -v "$parent" || echo "${SHELL:-/bin/sh}")" ;;
  *) set -- "${SHELL:-/bin/sh}" ;;
  esac
fi
cmd=""
for arg in "$@"; do
  cmd="${cmd:+$cmd }$(quote "$arg")"
done

if [ -n "${REX_SESSION:-}" ] && [ -n "${REX_BLOCK:-}" ] && command -v rex >/dev/null 2>&1; then
  # shellcheck disable=SC2016 # a jq program
  label=$(rex api call -s "$REX_SESSION" session.describe_block \
    "$("$jq_bin" -nc --arg b "$REX_BLOCK" '{block_id: $b}')" 2>/dev/null | "$jq_bin" -r '.block.label // empty' || true)
  if [ -n "$label" ]; then
    relabel "R"
    trap 'relabel "$label"' EXIT
  fi
fi

# Only the file's base name goes to the screen: the directory holds the name.
echo "rec: recording ${file##*/} (exit to stop)" >&2
export ASCIINEMA_REC=1 REC_NAME="$name" REC_FILE="$file"
# fish_history names may only hold letters, digits and underscores; the
# checksum keeps names like a/b and a-b apart.
fish_history="rec_$(printf '%s' "$name" | tr -c 'A-Za-z0-9' '_')_$(printf '%s' "$name" | cksum | cut -d ' ' -f 1)"
export fish_history
status=0
"$asciinema_bin" rec --output-format asciicast-v3 --overwrite --quiet --return --title "$name" --command "$cmd" "$file" || status=$?
# --return passes on the recorded command's status, so judge the capture by
# the file: asciinema writes its header before it starts the command, so a
# recording that never ran has no output ("o") or exit ("x") event.
if ! grep -q '^\[[^,]*, *"[ox]",' "$file" 2>/dev/null; then
  rm -f "$file"
  fail "nothing was recorded"
fi
echo "rec: saved ${file##*/}" >&2
exit "$status"
