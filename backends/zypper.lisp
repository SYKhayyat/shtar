;;;; zypper -- openSUSE and SUSE Linux Enterprise.

(defbackend zypper
  :check  "zypper --quiet search --installed-only --match-exact {1} | grep -qw '{1}'"
  :apply  "sudo zypper --non-interactive install -y {1}"
  :revert "sudo zypper --non-interactive remove -y {1}"
  :list   "zypper --quiet search --installed-only | sed -n 's/^i *| *\\([^ |]*\\).*/\\1/p'")
