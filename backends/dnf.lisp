;;;; dnf -- Fedora, RHEL and friends.

(defbackend dnf
  :check  "dnf list --installed {1} >/dev/null 2>&1"
  :apply  "sudo dnf install -y {1}"
  :revert "sudo dnf remove -y {1}"
  :list   "dnf list --installed 2>/dev/null | tail -n +2 | cut -d' ' -f1")
