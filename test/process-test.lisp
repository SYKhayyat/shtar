;;;; process-test.lisp -- a timed-out command must not leave its process open.
;;;;
;;;; A fresh image loads the system and runs short timeouts; the lowest free
;;;; file descriptor number tells whether the abandoned processes were closed.

(require :asdf)
(let ((here (make-pathname :defaults *load-truename* :name nil :type nil :version nil)))
  (asdf:load-asd (merge-pathnames "../shtar.asd" here)))
#-win32 (require :sb-posix)
(let ((*standard-output* *error-output*))
  (asdf:load-system :shtar))

#-win32
(let ((before (sb-posix:open "/dev/null" sb-posix:o-rdonly)))
  (sb-posix:close before)
  (dotimes (i 20)
    (shtar.process:run-sh-with-timeout "sleep 5" 0.02))
  (let* ((after (sb-posix:open "/dev/null" sb-posix:o-rdonly))
         (leaked (- after before)))
    (sb-posix:close after)
    (format t "timed-out process fd growth: ~a~%" leaked)
    (when (> leaked 5)
      (sb-ext:exit :code 1))))
#+win32 (format t "timed-out process fd growth is not counted on Windows~%")
