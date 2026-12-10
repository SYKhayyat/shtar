;;;; example config -- a whole file, and it is Lisp.
;;;;
;;;; Meant to be copied to ~/.config/shtar/config.lisp with example/ beside it,
;;;; which is why the paths below start at ~/.config/shtar.
;;;;
;;;; Every statement below only *records* what you asked for. Nothing runs until
;;;; you type `shtar sync'. `shtar check' and `shtar emit sh' read the same file
;;;; and touch nothing.

;;; A loop is a loop. There is no `each:' key to learn.
(dolist (path '("~/.local/bin"
                "~/.local/share/notes"))
  (dir path))

;;; A link from this repo into place, and a copy that is compared by content.
(symlink "~/.config/shtar/example/notes.rc" "~/.notes.rc")

;;; Things that shall NOT be here. Works on any backend, because it is a
;;; property of the statement and not of the backend.
(absent (dir "~/.local/share/obsolete"))

;;; A decision, made when the file is read, in plain Common Lisp.
(when (string= (or (sb-ext:posix-getenv "USER") "") "shaul")
  (dir "~/.local/share/only-for-shaul"))

;;; A backend in its canonical form, so a backend with a script of its own has
;;; something to point at. Note the quotes: a verb is a function, so its
;;; arguments are evaluated -- a literal name is "hello" or 'hello, and a
;;; variable holding "hello" works as itself.

;;; Anything you want and the tool does not do, you write here and run by name:
(defun declared ()
  (format nil "~a statement~:p in this file" (length (statements))))
(pipe "hello")

;;; Packages, if this machine has apt (it writes them out for you):
;;;   (dolist (tool '("ripgrep" "jq")) (apt tool))
;;;   (absent (apt "telnet"))
