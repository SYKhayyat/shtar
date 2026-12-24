;;;; brew -- Homebrew formulae, on macOS or Linux.
(defbackend brew
  :check  "brew list --versions -- {1} >/dev/null"
  :check-many "printf '%s ' {} | xargs -n 200 brew list --versions -- 2>/dev/null | cut -d' ' -f1"
  :apply  "brew install -- {1}"
  :revert "brew uninstall -- {1}"
  :list   "brew leaves"
  :lock   "brew list --versions -- {1} | cut -d' ' -f2")
