;;;; pipx -- python command line tools, each in its own environment.
(defbackend pipx
  :check  "pipx list --short | cut -d' ' -f1 | grep -qxF -- {1}"
  :apply  "pipx install -- {1}"
  :revert "pipx uninstall -- {1}"
  :list   "out=$(pipx list --short 2>/dev/null) || exit $?; printf '%s\\n' \"$out\" | cut -d' ' -f1"
  :list-complete t)
