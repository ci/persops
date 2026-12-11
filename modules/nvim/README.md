# nvim config

## Oxide repos

- Rust: rust-analyzer runs clippy on save with default features only. Set
  features for a repo in a `rust-analyzer.toml` at its root.
- Hubris: launch from the checkout root with the task to analyze, e.g.
  `HUBRIS_TASK=app/cosmo/rev-a.toml:control_plane_agent nvim`, so
  rust-analyzer runs through `cargo xtask rust-analyzer`.
- illumos-gate: buffers get hard tabs (8), no format-on-save, and cstyle
  (`-cpP`, as in `git pbchk`) diagnostics. clangd gets fallback flags: one
  client for `usr/src/uts` (`_KERNEL`), one for userland. Build the cscope
  database with `<leader>Cb` from the checkout root; `<leader>C` holds the
  other cscope queries.

## Toolchains

gopls, delve, marksman and ruby-lsp come from nix (`modules/programming.nix`),
not Mason. Mason builds gopls and delve with nix's go, and they break once
garbage collection removes the glibc they link. Mason's marksman is a
self-contained .NET build that finds no ICU on NixOS, so marksman comes from
nix on Linux only; on macOS nix would build .NET and Swift from source, and
Mason's copy works. nix's ruby wrapper pins
`GEM_PATH`, so it never sees Mason's ruby-lsp gem; ruby-lsp sits in that
wrapper's gem set instead. `mason.lua` uninstalls Mason's copies once the nix
ones are in the home-manager profile. rust-analyzer also comes from nix and rejects old
toolchains, so a weekly `rustup-stable` timer (a launchd agent on macOS) runs
`rustup update stable`.
