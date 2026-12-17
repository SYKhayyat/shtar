;;;; demo/config.lisp -- the whole idea in one screen.
;;;;
;;;;   shtar check --dir demo    what is missing; touches nothing
;;;;   shtar sync  --dir demo    make it so
;;;;   shtar check --dir demo    nothing left to do
;;;;
;;;; Every statement lands under $HOME/shtar-demo, so a demo run cannot change
;;;; anything else on the machine.

;; A loop is a loop: this is Common Lisp, not a config dialect.
(dolist (path '("~/shtar-demo/bin" "~/shtar-demo/notes"))
  (dir path))

;; A copy, compared by content -- edit the source and sync puts it back.
(defparameter *here* (make-pathname :defaults (pathname (config-path))
                                    :name nil :type nil :version nil))
(file (namestring (merge-pathnames "files/notes.rc" *here*))
      "~/shtar-demo/notes/notes.rc")

;; A link that shall point at it.
(symlink "~/shtar-demo/notes/notes.rc" "~/shtar-demo/notes.rc")

;; And the other direction: this shall NOT be here.
(absent (dir "~/shtar-demo/obsolete"))
