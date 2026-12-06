return {
  "neovim/nvim-lspconfig",
  opts = {
    servers = {
      -- From nix (modules/programming.nix); see mason.lua.
      gopls = { mason = false },
      marksman = { mason = false },
      ruby_lsp = { mason = false },
      vtsls = {
        settings = {
          typescript = {
            tsserver = {
              -- default heap was the perf pain that originally drove
              -- the move to typescript-tools
              maxTsServerMemory = 6144,
            },
          },
        },
      },
    },
  },
}
