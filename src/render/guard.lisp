(in-package :shtar.render)
(defun absent-gate (check command)
  (let ((a (shtar.presence:program-of check))
        (b (shtar.presence:program-of command)))
    (and a b
         (format nil "command -v ~a >/dev/null 2>&1 || command -v ~a >/dev/null 2>&1"
                 (sh-quote a) (sh-quote b)))))
(defun missing-check-test (check command)
  "A test true when CHECK's program is gone and COMMAND's is not known to be gone."
  (let ((a (shtar.presence:program-of check))
        (b (shtar.presence:program-of command)))
    (and a
         (if b
             (format nil "! command -v ~a >/dev/null 2>&1 && command -v ~a >/dev/null 2>&1"
                     (sh-quote a) (sh-quote b))
             (format nil "! command -v ~a >/dev/null 2>&1" (sh-quote a))))))
(defun checked-guard (statement label action check command)
  "The gate and the check/action guard as one shell line."
  (let ((gate (absent-gate check command))
        (failure (failure-statement label action)))
    (if (stmt-inverted statement)
        (format nil "~@[if ~a; then ~]if ( ~a ) >/dev/null 2>&1; then if ! ( ~a ); then ~a; fi; fi~@[; fi~]"
                gate check command failure gate)
        (format nil "~@[if ~a; then ~]if ! ( ~a ) >/dev/null 2>&1; then if ! ( ~a ); then ~a; fi; fi~@[; fi~]"
                gate check command failure gate))))
(defun failure-statement (label action)
  "The shell that reports a failed LABEL and remembers it for the exit."
  (format nil "printf '%s\\n' ~a >&2; status=1" (sh-quote (format nil "shtar: ~a (~(~a~)) failed" label action))))
(defun check-missing-prefix (check)
  "A shell test true when CHECK's program is not on this machine."
  (let ((program (shtar.presence:program-of check)))
    (and program
         (format nil "! command -v ~a >/dev/null 2>&1" (sh-quote program)))))
(defun fail-guard (check inverted failure)
  "An if that reports FAILURE when CHECK says the action is needed."
  (if inverted
      (format nil "if ( ~a ) >/dev/null 2>&1; then ~a; fi" check failure)
      (format nil "if ! ( ~a ) >/dev/null 2>&1; then ~a; fi" check failure)))
(defun wrap-check-missing (check failure body)
  "BODY, or FAILURE when CHECK's program is not on this machine."
  (let ((missing (check-missing-prefix check)))
    (if missing
        (format nil "if ~a; then ~a; else ~a; fi" missing failure body)
        body)))
(defun write-action-failure (out statement label action check)
  "Fail where sync would need an action this backend cannot spell."
  (let ((failure (failure-statement label action)))
    (format out "~a~%"
            (if (null check)
                failure
                (wrap-check-missing check failure
                                    (fail-guard check (stmt-inverted statement) failure))))))
