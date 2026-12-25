;;;; cargo -- binaries installed by `cargo install'. No :list: cargo cannot say
;;;; what it installed without reading its own bookkeeping, so `--prune' skips it.

(defbackend cargo
  :check  "cargo --version >/dev/null 2>&1 && test -x ~/.cargo/bin/{1}"
  :apply  "cargo install --locked -- {1}"
  :revert "cargo uninstall -- {1}")
