;;;; apk -- Alpine Linux.

(defbackend apk
  :check  "apk info -e -- {1} >/dev/null 2>&1"
  :apply  "sudo apk add -- {1}"
  :revert "sudo apk del -- {1}"
  :list   "apk info")
