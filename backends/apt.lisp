;;;; apt -- Debian packages. Four commands, one line each.

(defbackend apt
  :check  "dpkg -s {1}"
  :apply  "sudo apt-get install -y {1}"
  :revert "sudo apt-get remove -y {1}"
  :list   "dpkg-query -f '${binary:Package}\n' -W")
