;;;; apt -- Debian packages. Four commands, one line each.

(defbackend apt
  :check  "dpkg -s {1}"
  :check-many "printf '%s ' {} | xargs -n 200 dpkg-query -f '${Package}\\n' -W 2>/dev/null || true"
  :apply  "sudo apt-get install -y {1}"
  :revert "sudo apt-get remove -y {1}"
  :list   "dpkg-query -f '${binary:Package}\\n' -W"
  :lock   "dpkg-query -W -f '${Version}' {1}")   ; the record keeps the version
