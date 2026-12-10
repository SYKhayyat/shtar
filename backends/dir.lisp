;;;; dir -- a directory that shall exist. `rmdir' rather than `rm -rf': a
;;;; directory that has been used is never destroyed by an `absent'.

(defbackend dir
  :check  "test -d '{1}'"
  :apply  "mkdir -p '{1}'"
  :revert "rmdir '{1}'")
