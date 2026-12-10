;;;; brew -- Homebrew formulae, on macOS or Linux.
(defbackend brew
  :check  "brew list --versions {1} >/dev/null"
  :apply  "brew install {1}"
  :revert "brew uninstall {1}"
  :list   "brew leaves"
  :lock   "brew list --versions {1} | cut -d' ' -f2")
