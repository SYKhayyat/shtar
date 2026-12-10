;;;; The config language. Its verbs are interned here at load time, one per
;;;; backend, plus the two builtins. It uses CL, so the config file is Lisp:
;;;; `if`, `dolist`, `mapcar`, `let`, `defun` all work, because it *is* CL.

(in-package :cl-user)

(defpackage :shtar-user
  (:use :cl)
  (:shadow #:absent #:include)
  (:export #:*provided*))
