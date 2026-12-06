{ config, currentSystemProfile, ... }:
{
  programs.neovim = {
    enable = true;
    defaultEditor = true;
    viAlias = true;
    vimAlias = true;
    withPython3 = true;
    # No Ruby rplugins, and the provider exports a read-only GEM_HOME that
    # breaks ruby-lsp's composed bundle install.
    withRuby = false;
    # Do not write HM's generated init.lua into the live checkout symlink.
    sideloadInitLua = true;
    # Lets the shared live Lua config tell personal and work hosts apart.
    initLua = ''
      vim.g.persops_profile = "${currentSystemProfile}"
    '';
  };

  xdg.configFile."nvim" = {
    # Live checkout so lua edits do not need `make switch`. Requires ~/p/privops.
    source = config.lib.file.mkOutOfStoreSymlink "${config.home.homeDirectory}/p/privops/modules/nvim";
  };
}
