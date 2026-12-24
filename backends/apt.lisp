;;;; apt -- Debian packages. Four commands, one line each.

(defbackend apt
  :check  "dpkg-query -W -f '${db:Status-Status}' -- {1} 2>/dev/null | grep -qx installed"
  :check-many "printf '%s ' {} | xargs -n 200 dpkg-query -W -f '${db:Status-Status} ${binary:Package}\\n' -- 2>/dev/null | sed -n 's/^installed //p' || true"
  :apply  "sudo apt-get install -y -- {1}"
  :revert "sudo apt-get remove -y -- {1}"
  :list   "out=$(dpkg-query -W -f '${db:Status-Status} ${binary:Package}\\n' 2>/dev/null) || exit $?; printf '%s\\n' \"$out\" | sed -n 's/^installed //p'"
  :lock   "dpkg-query -W -f '${Version}' -- {1}")   ; the record keeps the version
