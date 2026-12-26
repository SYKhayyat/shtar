;;;; apt -- Debian packages. Four commands, one line each.
;;;;
;;;; A declared name is satisfied by an installed package of that name OR by an
;;;; installed package that Provides it (`libc-dev' is provided by `libc6-dev'):
;;;; dpkg-query never matches a virtual name, so the names are matched here, and
;;;; --prune asks :covers which installed packages the file already covers. A
;;;; bare declared name stands for the native architecture; name:arch matches
;;;; only that architecture (or a bare installed name when arch is native).

(defbackend apt
  :check  "dpkg-query -W -f '${db:Status-Status} ${binary:Package} ${Provides}\\n' 2>/dev/null | sed -n 's/^installed //p' | tr ',()=' '    ' | tr -s ' \\n' '\\n' | while read -r t; do printf '%s\\n' \"$t\"; case $t in (*:*) printf '%s\\n' \"${t%%:*}\" ;; (*) if [ -z \"${nd:-}\" ]; then m=$(uname -m 2>/dev/null); case $m in (x86_64|amd64) nat=amd64;; (aarch64|arm64) nat=arm64;; (i?86) nat=i386;; (armv7*|armv6*) nat=armhf;; (ppc64le) nat=ppc64el;; (riscv64) nat=riscv64;; (s390x) nat=s390x;; (*) nat=$m;; esac; nd=1; fi; if [ -n \"$nat\" ]; then printf '%s\\n' \"$t:$nat\"; fi ;; esac; done | grep -qxF -- {1}"
  :check-many "m=$(uname -m 2>/dev/null); case $m in (x86_64|amd64) nat=amd64;; (aarch64|arm64) nat=arm64;; (i?86) nat=i386;; (armv7*|armv6*) nat=armhf;; (ppc64le) nat=ppc64el;; (riscv64) nat=riscv64;; (s390x) nat=s390x;; (*) nat=$m;; esac; seen=$(printf '%s ' {} | xargs -n 200 dpkg-query -W -f '${db:Status-Status} ${binary:Package} ${Provides}\\n' -- '*' 2>/dev/null | sed -n 's/^installed //p' | tr ',()=' '    ' | tr -s ' \\n' '\\n'); for w in {}; do if printf '%s\\n' \"$seen\" | while read -r t; do printf '%s\\n' \"$t\"; case $t in (*:*) printf '%s\\n' \"${t%%:*}\" ;; (*) if [ -n \"$nat\" ]; then printf '%s\\n' \"$t:$nat\"; fi ;; esac; done | grep -qxF -- \"$w\"; then printf '%s\\n' \"$w\"; fi; done"
  :covers "m=$(uname -m 2>/dev/null); case $m in (x86_64|amd64) nat=amd64;; (aarch64|arm64) nat=arm64;; (i?86) nat=i386;; (armv7*|armv6*) nat=armhf;; (ppc64le) nat=ppc64el;; (riscv64) nat=riscv64;; (s390x) nat=s390x;; (*) nat=$m;; esac; dpkg-query -W -f '${db:Status-Status} ${binary:Package} ${Provides}\\n' 2>/dev/null | sed -n 's/^installed //p' | tr ',()=' '    ' | while read -r pkg rest; do cand=$(printf '%s\\n' \"$pkg\" $rest | while read -r t; do printf '%s\\n' \"$t\"; case $t in (*:*) printf '%s\\n' \"${t%%:*}\" ;; (*) if [ -n \"$nat\" ]; then printf '%s\\n' \"$t:$nat\"; fi ;; esac; done); for w in {}; do if printf '%s\\n' \"$cand\" | grep -qxF -- \"$w\"; then printf '%s\\n' \"$pkg\"; break; fi; done; done"
  :apply  "sudo apt-get install -y -- {1}"
  :revert "sudo apt-get remove -y -- {1}"
  :list   "out=$(dpkg-query -W -f '${db:Status-Status} ${binary:Package}\\n' 2>/dev/null) || exit $?; printf '%s\\n' \"$out\" | sed -n 's/^installed //p'"
  :lock   "dpkg-query -W -f '${Version}' -- {1}")   ; the record keeps the version
