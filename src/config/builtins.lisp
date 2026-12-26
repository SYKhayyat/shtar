;;;; The builtins of the config language.
;;;;
;;;; Everything else a config can call is a backend, defined in backends/*.lisp
;;;; and interned into this same package. These two are the only words the tool
;;;; itself spells, plus the one fact about the config being run.

(in-package :shtar-user)

(defun absent (statement)
  "Invert STATEMENT: (absent (apt firefox)) means firefox shall not be installed.
Works on any backend, because it is a property of the statement -- the backend
is only ever asked `check' and `revert' instead of `check' and `apply'."
  (unless (shtar.statement:stmt-p statement)
    (fail-absent statement))
  (setf (shtar.statement:stmt-inverted statement)
        (not (shtar.statement:stmt-inverted statement)))
  statement)

(defun fail-absent (statement)
  (shtar.conditions:fail
   'shtar.conditions:config-error
   "absent needs a statement, got ~a -- write (absent (apt firefox))"
   (shtar.statement:short statement)))

(defun include (path)
  "Read another file here, relative to the file that says INCLUDE, else from the
--lib-dir directories. Not LOAD: the included file adds statements to this run."
  (shtar.reader:read-and-eval-file (included-file path)))

(defun included-file (path)
  (let ((full (include-pathname path)))
    (or (probe-file (merge-pathnames full (site-directory)))
        (some (lambda (dir) (probe-file (merge-pathnames full dir)))
              (reverse shtar.reader:*include-path*))
        (merge-pathnames full (site-directory)))))

(defun include-text (path)
  "PATH as the text an include names, `~' expanded."
  (shtar.text:home-expand (if (stringp path) path (princ-to-string path))))
(defun literal-include (text)
  "TEXT read literally: * ? and [ in an include name are not wildcards."
  (if (string= text "") text (shtar.text:literal-namestring text)))
(defun include-pathname (path)
  "PATH as written, `~' expanded and `.lisp' added when it names no type."
  (let* ((expanded (include-text path))
         (relative (pathname (literal-include expanded))))
    (if (pathname-type relative)
        relative
        (make-pathname :defaults relative :type "lisp"))))

(defun site-directory ()
  "The directory of the file being read, so includes resolve beside it."
  (let ((file (car shtar.conditions:*site*)))
    (if file
        (make-pathname :defaults (pathname file) :name nil :type nil :version nil)
        (pathname "./"))))

(defun config-path ()
  "The config file being run, as an absolute path; NIL for standard input."
  shtar.record:*record-key*)

(defparameter *provided* nil
  "Every function the tool itself put in this package: the builtins here and the
vocabulary imported after them, filled in by vocabulary.lisp. What is not in here,
and is not a backend, is a function you wrote.")
