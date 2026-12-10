;;;; parallel.lisp -- threads, and nothing else.

(in-package :shtar.parallel)

(defun over-groups (groups function)
  "Call FUNCTION on each group, concurrently, and return the results in order.

One thread per group, and no cap: a group is a backend, so the count is the
number of backends in the file. Nothing is shared -- each thread returns its own
result and the parent appends -- so there is no lock in this program and no
state to race on."
  (let ((threads (mapcar (lambda (group)
                           (sb-thread:make-thread (lambda () (funcall function group))))
                         groups)))
    (mapcar #'sb-thread:join-thread threads)))
