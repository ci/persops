{
  lib,
  pkgs,
  ...
}:
let
  # `rec` is a Nix keyword, hence recCmd. No runtimeInputs: their PATH entries
  # would carry into the recorded shell (GNU sed/coreutils ahead of the BSD ones
  # on macOS), so the two tools that aren't on every host come by store path.
  recCmd = pkgs.writeShellApplication {
    name = "rec";
    text = ''
      asciinema_bin=${lib.getExe pkgs.asciinema}
      jq_bin=${lib.getExe pkgs.jq}
    ''
    + builtins.readFile ./rec/rec.sh;
  };
  recSshMatch = pkgs.writeShellApplication {
    name = "rec-ssh-match";
    text = builtins.readFile ./rec/rec-ssh-match.sh;
  };
in
{
  home.packages = [
    pkgs.asciinema
    recCmd
    recSshMatch
  ];

  programs.fish.interactiveShellInit = builtins.readFile ./rec/rec.fish;
}
