;;;; file -- (file SOURCE DESTINATION), compared by content, so editing the
;;;; source and syncing again is a copy and not a no-op.

(defbackend file
  :check  "cmp -s -- {1} {2}"
  :apply  "mkdir -p -- \"$(dirname -- {2})\" && install -m 0644 -- {1} {2}"
  :revert "rm -f -- {2}")
