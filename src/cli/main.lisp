(in-package :shtar.cli)

(defun main (arguments)
  "Every failure mode gets its own exit code, so a caller can tell `you stopped me'
from `your config is wrong' from `the machine refused' from `shtar broke'."
  (handler-case (dispatch arguments)
    (sb-sys:interactive-interrupt () (interrupted))
    (config-error (condition) (report-error condition) 2)
    (backend-error (condition) (report-error condition) 2)
    (shtar-error (condition) (report-error condition) 3)
    (serious-condition (condition) (report-error condition) 4)))

(defun interrupted ()
  (format *error-output*
          "shtar: interrupted. Its own command was stopped, and the record already says what it had made true.~%")
  130)

(defun report-error (condition)
  (format *error-output* "shtar: ~a~%" condition))

(defun main-entry ()
  (sb-ext:exit :code (main (arguments))))
