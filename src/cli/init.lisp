;;;; shtar init: one file, and it works. The tour is the documentation you run.

(in-package :shtar.cli)

(defparameter *starter-config*
  ";;;; shtar reads this file and records what it says. It runs nothing while
;;;; reading: check probes, sync converges, emit prints.

;; A backend is data: the command to run for each action. {1} is the first
;; argument, shell-quoted for you, so a path with a space or a quote still works.
(defbackend hello
  :check  \"test -f {1}\"
  :apply  \"mkdir -p -- \\\"$(dirname -- {1})\\\" && printf 'hello\\\\n' > {1}\"
  :revert \"rm -f -- {1}\")

;; One line per thing this machine shall have. ~ is your home directory.
(hello \"~/.local/share/shtar/demo/hello.txt\")

;; (absent (hello \"...\")) is the other direction: it shall NOT be there, and
;; sync removes it.

;; This file is Lisp, so a line can be computed:
;;   (dolist (name '(\"a\" \"b\"))
;;     (hello (format nil \"~a/demo/~a\" (home) name)))

;; Most configs want packages from this machine's own manager, whichever it is:
;;   (include \"managers\")     ; lib/managers.lisp, found with --lib-dir
;;   (pkg \"ripgrep\")          ; apt, dnf, pacman: whichever is here, once
;;   (pkg \"nodejs\" :dnf \"node\")

;; A backend can also be a Lisp function, with no shell at all:
;;   (defbackend notes :lisp (lambda (action args) ...))

;; Next: shtar check --dir <this directory>, then shtar sync.
")

(defun starter-file (directory)
  "DIRECTORY read literally, with the starter config's name."
  (merge-pathnames "config.lisp"
                   (as-directory (shtar.text:literal-namestring directory))))
(defun run-init (options)
  "Write a config that already works, and say what to run next."
  (let* ((directory (or (first (getf options :positional)) (shtar-directory options)))
         (file (starter-file directory)))
    (when (probe-file file)
      (fail 'config-error "~a already exists; shtar init will not overwrite it" file))
    (write-starter file)
    (print-next-steps directory)
    0))

(defun write-starter (file)
  "Write FILE whole or not at all: a torn starter is refused as already existing."
  (let* ((file (merge-pathnames file))
         (temp (make-pathname :defaults file :name "config" :type "tmp")))
    (handler-case
        (progn (ensure-directories-exist file)
               (write-starter-file temp)
               (rename-file temp file))
      (error (condition)
        (ignore-errors (delete-file temp))
        (fail 'run-error "the config could not be written at ~a: ~a" file condition)))))
(defun write-starter-file (file)
  (with-open-file (out file :direction :output :if-exists :supersede :external-format :utf-8)
    (write-string *starter-config* out)))

(defun print-next-steps (directory)
  (let* ((literal (as-directory (shtar.text:literal-namestring directory)))
         (quoted (shtar.text:sh-quote (sb-ext:native-namestring literal))))
    (format t "wrote ~a~%next:~%  shtar check --dir ~a~%  shtar sync --dir ~a~%"
            (sb-ext:native-namestring (merge-pathnames "config.lisp" literal))
            quoted quoted)))
