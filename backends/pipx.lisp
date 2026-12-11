;;;; pipx -- python command line tools, each in its own environment.
(defbackend pipx
  :check  "pipx list --short | cut -d' ' -f1 | grep -qx {1}"
  :apply  "pipx install {1}"
  :revert "pipx uninstall {1}"
  :list   "pipx list --short | cut -d' ' -f1"
  :list-complete t)
