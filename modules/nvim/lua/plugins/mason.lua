return {
  "mason-org/mason.nvim",
  opts = function(_, opts)
    vim.list_extend(opts.ensure_installed, {
      "debugpy", -- Python
      "js-debug-adapter", -- JavaScript/TypeScript
      "codelldb", -- C/C++/Rust
      "stylua",
      "black",
      "gomodifytags",
      "impl",
      "goimports",
      "gofumpt",
    })
    -- These come from nix (modules/programming.nix): Mason's gopls and delve
    -- link a nix glibc path that GC removes, its marksman finds no ICU on
    -- NixOS (Linux only; macOS keeps Mason's), and nix's ruby wrapper pins
    -- GEM_PATH past Mason's ruby-lsp gem.
    -- Mason prepends its bin dir to PATH, so also drop copies it already has,
    -- once a switch has put the nix binary in the home-manager profile.
    local from_nix = { gopls = "gopls", delve = "dlv", ["ruby-lsp"] = "ruby-lsp" }
    if vim.fn.has("linux") == 1 then
      from_nix.marksman = "marksman"
    end
    opts.ensure_installed = vim.tbl_filter(function(pkg)
      return not from_nix[pkg]
    end, opts.ensure_installed)
    local profile_bin = "/etc/profiles/per-user/" .. vim.uv.os_get_passwd().username .. "/bin/"
    vim.schedule(function()
      local registry = require("mason-registry")
      for name, bin in pairs(from_nix) do
        if registry.is_installed(name) and vim.fn.executable(profile_bin .. bin) == 1 then
          registry.get_package(name):uninstall()
        end
      end
    end)
  end,
}
