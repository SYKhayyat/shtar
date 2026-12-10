;;;; Starting processes and stopping them. Knows nothing about statements.
;;;;
;;;; A command runs in a shell, so the work is a *tree*: `sudo apt-get install' is
;;;; a grandchild, and it holds the package lock. Abandoning one must stop the
;;;; work, or "timed out" describes shtar rather than the machine. So abandonment
;;;; signals the process *group* -- SBCL gives every child one of its own
;;;; (pgid = pid), which makes that a single call: no setsid to find, no /proc to
;;;; walk.

(in-package :cl-user)

(eval-when (:compile-toplevel :load-toplevel :execute)
  #-win32 (require :sb-posix))   ; kill(2), so one signal can name a group

(defpackage :shtar.process
  (:use :cl :shtar.conditions)
  (:export #:spawn #:kill-tree #:abandon #:run-sh #:run-sh-with-timeout #:succeeded
           #:*shell*
           #:*env* #:*lock*))
