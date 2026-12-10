(in-package :shtar.process)

(defvar *env* nil
  "NAME=VALUE strings added to every backend's environment: SHTAR_DIR and
SHTAR_BACKEND_DIR. A backend should not have to guess where it lives.")

(defvar *lock* nil
  "The lock the record holds for the statement being applied, or NIL. A command
backend sees it as $SHTAR_LOCK; a :lisp backend reads *LOCK*. Honoring it -- to
reinstall the version that was there -- is the backend's choice, not the tool's.")

(defparameter *shell* #-win32 "/bin/sh" #+win32 "sh"
  "Templates are shell. On Windows that is the sh on PATH, from Git or MSYS2.")

(defun environment ()
  (append (sb-ext:posix-environ) *env*
          (when *lock* (list (format nil "SHTAR_LOCK=~a" *lock*)))))

(defun succeeded (code)
  (and (integerp code) (zerop code)))
