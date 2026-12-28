;;;; zypper -- openSUSE and SUSE Linux Enterprise.

(defbackend zypper
  :check  "zypper --quiet search --installed-only --name --match-exact -- {1} 2>/dev/null | sed -n 's/^ *i+* *| *\\([^ |]*\\).*| *package *$/\\1/p' | grep -qxF -- {1}"
  :apply  "sudo zypper --non-interactive install -y -- {1}"
  :revert "sudo zypper --non-interactive remove -y -- {1}"
  :list   "out=$(zypper --quiet search --installed-only --type package 2>/dev/null) || exit $?; printf '%s\\n' \"$out\" | sed -n 's/^i+* *| *\\([^ |]*\\).*| *package *$/\\1/p'")
