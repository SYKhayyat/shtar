;;;; symlink -- (symlink SOURCE DESTINATION). Idempotent: a second sync of an
;;;; unchanged link does nothing, and changing the source moves the link.

(defbackend symlink
  :check  "test \"$(readlink -- {2})\" = {1}"
  :apply  "mkdir -p -- \"$(dirname -- {2})\" && ( test ! -d {2} || test -L {2} ) && ln -sfn -- {1} {2}"
  :revert "rm -f -- {2}")
