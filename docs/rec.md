# rec: terminal recordings

`rec` (modules/rec.nix) records terminal sessions with asciinema, as an audit
trail for work on customer servers and for ad hoc recordings. Recordings are
plain files on the host: rec never uploads them, and host backups (restic and
Time Machine on the Mac) keep them like the rest of the home directory.

## Recording

- `rec NAME` records a new copy of the current shell until `exit`;
  `rec NAME -- CMD...` records a command. Files go to
  `~/rec/NAME/<YYYYmmdd-HHMMSS>.cast` (0700 directories, 0600 files). A `/` in
  NAME groups recordings, as in `customer/host`.
- In Rex, prefix+a ("Record This Session with asciinema…") asks for a name and
  records every pane of the session from its next prompt; run it again to stop
  new panes. "Record This Pane with asciinema…" records just the current pane.
  Nothing is typed into the panes: each pane's shell hands over to `rec` at its
  next prompt, and the pane closes when the recorded shell exits. If you move
  a tab before that prompt, the destination session decides whether to record.
  A pane-specific request follows the pane. Moving a recording in progress
  doesn't change its file or stop it.
- While recording, the Rex pane label reads "R" and the starship prompt shows a
  red R. The name stays off screen: it only goes into the file path.

## Recording ssh automatically

List hosts in `~/.config/rec/hosts`, one shell glob per line, with an optional
group:

```
*.customer.example   customer
db-*
```

Interactive `ssh` to a matching host then runs under `rec`, saved as
`~/rec/[GROUP/]HOST/<timestamp>.cast`. Background (`-f`, `ssh ... &`),
no-session (`-G`, `-O`) and verbose (`-v`) ssh run unrecorded. `command ssh`
skips the wrapper. With no hosts listed, `ssh` is left alone.

## Keeping names off a shared screen

Each recording has its own fish history, so autosuggestions in one recording
never show another's commands. Lines that run `rec NAME` or ssh to a listed
host stay out of everyday fish and Atuin history, and inside a recording Atuin
is off (Ctrl+R searches only that recording's history). Not covered: ssh
<Tab> completion (hosts from ssh_config and known_hosts) and Rex session or
tab names. The filter reads the command line without running it, so a name
that only appears after expansion (`ssh $host`) also keeps the line out, and
odd forms may slip through.

The ssh wrapper is a fish function, which fish always runs in the foreground,
so it starts `ssh ... &` as a real background job itself. With two ssh jobs on
one line and expanded arguments (`ssh -N $tunnel & ssh $target`) it can't tell
them apart: put the tunnel on its own line.

## Reading recordings

- Play back: `asciinema play -i 2 FILE` (idle time capped at 2 s).
- Search: `asciinema convert -f txt FILE OUT.txt`, then grep `OUT.txt`.
