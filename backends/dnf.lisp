;;;; dnf -- Fedora, RHEL and friends.

(defbackend dnf
  :check  "dnf list --installed -- {1} >/dev/null 2>&1"
  :apply  "sudo dnf install -y -- {1}"
  :revert "sudo dnf remove -y -- {1}"
  :list   "out=$(dnf list --installed 2>/dev/null) || exit $?; printf '%s\\n' \"$out\" | sed -n 's/^\\([^ ]*\\.[^ .][^ .]*\\) .*/\\1/p' | sed 's/\\.[^.]*$//'")
