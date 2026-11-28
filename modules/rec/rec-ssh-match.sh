# rec-ssh-match ARGS...: given ssh's arguments, print the recording name and
# exit 0 when the destination matches a pattern in
# ${XDG_CONFIG_HOME:-~/.config}/rec/hosts; exit 1 otherwise. Fish's ssh and
# history hooks (rec.fish) use it to decide whether to run ssh under `rec`.
# ssh that goes to the background or doesn't open a session (-f, -G, -O cmd,
# -o ForkAfterAuthentication=yes)
# still prints the name, for the history hook, but exits 2: a recording would
# hold the prompt until a background ssh closes its output. Verbose ssh (-v)
# exits 3 and isn't recorded either: a ControlPersist master it starts keeps
# its debug output on the terminal, and so the recording open.
#
# hosts file: one shell glob per line, matched against the destination host
# as typed (without user@, or ssh:// and :port), then an optional group:
#   *.customer.example   customer
#   db-*                          # recorded as ~/rec/<host>/...
# Recordings go to ~/rec/[GROUP/]<host>/<timestamp>.cast.
#
# It only parses the arguments: `ssh -G` would run ssh_config `Match exec`
# commands, and the history hook asks about every line that mentions ssh.

hosts="${XDG_CONFIG_HOME:-$HOME/.config}/rec/hosts"
if [ ! -s "$hosts" ]; then
  exit 1
fi

# ssh's options that take a value (ssh(1) SYNOPSIS). Like ssh, keep reading
# options after the destination (ssh host -fN), up to the remote command.
with_value=BbcDEeFIiJLlmOoPpQRSWw
dest=""
session=0
verbose=0
while [ $# -gt 0 ]; do
  arg=$1
  shift
  case "$arg" in
  --)
    [ -n "$dest" ] || dest=${1:-}
    break
    ;;
  -?*)
    # A cluster like -vp 22 or -p22: the first option that takes a value
    # takes the rest of the cluster, or else the next argument.
    flags=${arg#-}
    while [ -n "$flags" ]; do
      flag=${flags:0:1}
      flags=${flags:1}
      case "$flag" in
      f | G | O) session=2 ;;
      v) verbose=1 ;;
      esac
      case "$with_value" in
      *"$flag"*)
        value=$flags
        if [ -z "$flags" ]; then
          value=${1:-}
          shift || true
        fi
        # -o ForkAfterAuthentication=yes is -f spelled out.
        if [ "$flag" = o ]; then
          case "$(printf '%s' "$value" | tr '[:upper:]' '[:lower:]' | tr -d ' \t"')" in
          forkafterauthentication=yes | forkafterauthenticationyes) session=2 ;;
          esac
        fi
        break
        ;;
      esac
    done
    ;;
  *)
    [ -z "$dest" ] || break
    dest=$arg
    ;;
  esac
done

# user@host, or ssh://[user@]host[:port] where host may be a [bracketed] IPv6
# address; a plain destination never carries a port, so an IPv6 one stays whole.
case "$dest" in
ssh://*)
  dest=${dest#ssh://}
  dest=${dest%%/*}
  dest=${dest##*@}
  case "$dest" in
  \[*) dest=${dest%%]*} dest=${dest#[} ;;
  *) dest=${dest%%:*} ;;
  esac
  ;;
*) dest=${dest##*@} ;;
esac
[ -n "$dest" ] || exit 1

while read -r pattern group _ || [ -n "$pattern" ]; do
  case "$pattern" in
  "" | "#"*) continue ;;
  esac
  # shellcheck disable=SC2254 # the pattern is a glob on purpose
  case "$dest" in $pattern) ;; *) continue ;; esac
  case "$group" in "#"*) group="" ;; esac
  printf '%s\n' "${group:+$group/}$dest"
  [ "$session" != 0 ] || [ "$verbose" = 0 ] || session=3
  exit "$session"
done <"$hosts"
exit 1
