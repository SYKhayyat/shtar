(in-package :shtar.engine)
(defun plan (statements &optional prune)
  "What a sync would do, done to nothing: CHECK, plus what --prune would remove
as :orphan. A removal is an :orphan, or :missing on an inverted statement."
  (append (check-all statements)
          (when prune (prune-plan statements))))
(defun prune-plan (statements)
  (multiple-value-bind (candidates skips) (prune-scan statements)
    (append (mapcar (lambda (statement)
                      (make-result statement :orphan
                                   "not in the file; --prune will remove it"))
                    candidates)
            skips)))
