;;;; parallel.lisp -- threads, and nothing else.

(in-package :shtar.parallel)

(defun chunks (list size)
  (if (<= (length list) size)
      (list list)
      (loop for rest = list then (nthcdr size rest)
            while rest
            collect (subseq rest 0 (min size (length rest))))))

(defun over-groups (groups function &key jobs)
  "Call FUNCTION on each group, concurrently, and return the results in order.

GROUPS is a list of lists. One thread per group; JOBS caps how many run at once
(NIL means all of them). Nothing is shared: each thread returns its own result and
the parent appends, so there is no lock in this program and no state to race on."
  (let ((out '())
        (limit (max 1 (or jobs (length groups) 1))))
    (dolist (batch (chunks groups limit))
      (let ((threads (mapcar (lambda (group)
                               (sb-thread:make-thread (lambda () (funcall function group))))
                             batch)))
        (dolist (thread threads)
          (setf out (append out (list (sb-thread:join-thread thread)))))))
    out))
