return {
  "neovim/nvim-lspconfig",
  opts = {
    servers = {
      -- From nix (modules/programming.nix); see mason.lua.
      gopls = { mason = false },
      -- nix's marksman is Linux-only; macOS keeps Mason's copy.
      marksman = { mason = vim.fn.has("linux") == 0 },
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
