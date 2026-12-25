;;;; apt -- Debian packages. Four commands, one line each.
;;;;
;;;; A declared name is satisfied by an installed package of that name OR by an
;;;; installed package that Provides it (`libc-dev' is provided by `libc6-dev'):
;;;; dpkg-query never matches a virtual name, so the names are matched here, and
;;;; --prune asks :covers which installed packages the file already covers.

(defbackend apt
  :check  "p=$(printf '%s' {1} | sed 's/:.*//'); dpkg-query -W -f '${db:Status-Status} ${binary:Package} ${Provides}\\n' 2>/dev/null | sed -n 's/^installed //p' | tr ',()=' '    ' | tr -s ' \\n' '\\n' | sed 's/:.*//' | grep -qxF -- \"$p\""
  :check-many "seen=$(printf '%s ' {} | xargs -n 200 dpkg-query -W -f '${db:Status-Status} ${binary:Package} ${Provides}\\n' -- '*' 2>/dev/null | sed -n 's/^installed //p' | tr ',()=' '    ' | tr -s ' \\n' '\\n'); bare=$(printf '%s\\n' \"$seen\" | sed 's/:.*//'); for w in {}; do b=${w%%:*}; if printf '%s\\n' \"$seen\" | grep -qxF -e \"$w\" -e \"$b\" || printf '%s\\n' \"$bare\" | grep -qxF -- \"$w\"; then printf '%s\\n' \"$w\"; fi; done"
  :covers "dpkg-query -W -f '${db:Status-Status} ${binary:Package} ${Provides}\\n' 2>/dev/null | sed -n 's/^installed //p' | tr ',()=' '    ' | while read -r pkg rest; do b=${pkg%%:*}; for w in {}; do case \" $pkg $b $rest \" in *\" $w \"*|*\" ${w%%:*} \"*) printf '%s\\n' \"$pkg\"; break ;; esac; done; done"
  :apply  "sudo apt-get install -y -- {1}"
  :revert "sudo apt-get remove -y -- {1}"
  :list   "out=$(dpkg-query -W -f '${db:Status-Status} ${binary:Package}\\n' 2>/dev/null) || exit $?; printf '%s\\n' \"$out\" | sed -n 's/^installed //p'"
  :lock   "dpkg-query -W -f '${Version}' -- {1}")   ; the record keeps the version
