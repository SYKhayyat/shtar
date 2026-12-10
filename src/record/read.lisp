;;;; One form per config: (:config "/abs/config.lisp" :entries (ENTRY ...)).
;;;; Read with *read-eval* off: the record is data, and a planted #. in it must
;;;; not run as code the next time shtar starts.

(in-package :shtar.record)

(defun read-sections (&optional (path *record-path*))
  (if (not (probe-file path))
      '()
      (handler-case (read-forms path)
        (error (condition) (unreadable-record path condition)))))

(defun read-forms (path)
  (with-open-file (in path :external-format :utf-8)
    (with-standard-io-syntax
      (let ((*read-eval* nil)
            (*package* (find-package :shtar.record)))
        (loop for form = (read in nil in)
              until (eq form in)
              collect form)))))

(defun unreadable-record (path condition)
  (fail 'run-error
        "the record at ~a cannot be read (~a). It is what lets shtar remove only what it installed, so shtar will not guess: fix or delete it, or run with --no-record."
        path condition))
