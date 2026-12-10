;;;; verbs.lisp -- the builtins of the config language.
;;;;
;;;; Everything else a config can call is a backend, defined in backends/*.lisp
;;;; and interned into this same package. These three are the only words the
;;;; tool itself spells.

(in-package :shtar-user)

(defun absent (statement)
  "Invert STATEMENT: (absent (apt firefox)) means firefox shall not be installed.
Works on any backend, because it is a property of the statement -- the backend
is only ever asked `check' and `revert' instead of `check' and `apply'."
  (unless (shtar.statement:stmt-p statement)
    (shtar.conditions:fail
     'shtar.conditions:config-error
     "absent needs a statement, got ~a -- write (absent (apt firefox))"
     (shtar.statement:short statement)))
  (setf (shtar.statement:stmt-inverted statement)
        (not (shtar.statement:stmt-inverted statement)))
  statement)

(defun include (path)
  "Read another file here, relative to the file that says INCLUDE, else from the
--lib-dir directories. Not LOAD: the included file adds statements to this run."
  (let* ((expanded (shtar.template:home-expand
                    (if (stringp path) path (princ-to-string path))))
         (relative (pathname expanded))
         (full (if (pathname-type relative)
                   relative
                   (make-pathname :defaults relative :type "lisp"))))
    (shtar.sexp:read-and-eval-file
     (or (probe-file (merge-pathnames full (site-directory)))
         (some (lambda (dir) (probe-file (merge-pathnames full dir)))
               (reverse shtar.sexp:*include-path*))
         (merge-pathnames full (site-directory))))))

(defun site-directory ()
  "The directory of the file being read, so includes resolve beside it."
  (let ((file (car shtar.conditions:*site*)))
    (if file
        (make-pathname :defaults (pathname file) :name nil :type nil :version nil)
        (pathname "./"))))
