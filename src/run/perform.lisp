(in-package :shtar.run)
(defun perform (backend action args)
  "Do ACTION for BACKEND with ARGS. Returns (values done-p detail).
This is the one place a command backend and a Lisp backend meet: above it there
is one shape, below it there are two, and nothing else in the program knows."
  (if (backend-lisp backend)
      (perform-lisp backend action args)
      (perform-command backend action args)))
(defun perform-lisp (backend action args)
  (let ((function (backend-lisp backend))
        (seconds (backend-timeout backend)))
    (handler-case (call-lisp-timed function action args seconds)
      (sb-ext:timeout ()
        (values nil (format nil "timed out after ~a second~:p" seconds) t))
      (error (condition)
        (values nil (format nil "the :lisp backend signalled: ~a" condition) t)))))
(defun call-lisp-timed (function action args seconds)
  (if seconds
      (sb-ext:with-timeout seconds (call-lisp function action args))
      (call-lisp function action args)))
(defun call-lisp (function action args)
  "The function's answer as an action result; a missing second value is NIL."
  (multiple-value-bind (done detail) (funcall function action args)
    (lisp-result done detail)))
(defun lisp-result (done detail)
  (values (and done t) detail))
(defun perform-command (backend action args)
  (let ((command (command-for backend action args))
        (seconds (backend-timeout backend)))
    (cond
      ((null command) (values nil nil))
      ((null seconds) (run-without-timeout command))
      (t (run-with-timeout command seconds)))))
(defun run-without-timeout (command)
  (multiple-value-bind (output code) (run-sh command)
    (if (succeeded code)
        (values t nil)
        (values nil (report-failure command code output)))))
(defun run-with-timeout (command seconds)
  (multiple-value-bind (output code timed-out) (run-sh-with-timeout command seconds)
    (cond
      (timed-out (values nil (format nil "timed out after ~a second~:p: ~a"
                                     seconds command)))
      ((succeeded code) (values t nil))
      (t (values nil (report-failure command code output))))))
(defun report-failure (command code output)
  (let ((line (first-line output)))
    (format nil "~a (exit ~a)~@[ -- ~a~]" command code
            (unless (zerop (length line)) line))))
