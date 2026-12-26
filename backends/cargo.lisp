;;;; cargo -- binaries installed by `cargo install'. No :list: cargo cannot say
;;;; what it installed without reading its own bookkeeping, so `--prune' skips it.

(defbackend cargo
  :check  "cargo --version >/dev/null 2>&1 && cargo install --list 2>/dev/null | sed -n 's/^\\([^ ]*\\) v.*/\\1/p' | grep -qxF -- {1}"
  :apply  "cargo install --locked -- {1}"
  :revert "cargo uninstall -- {1}")
