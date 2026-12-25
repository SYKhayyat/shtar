(in-package :shtar.engine)
(defun prune (statements)
  "Remove what a :list backend provides and the config no longer declares."
  (multiple-value-bind (candidates skips) (prune-scan statements)
    (append (mapcar #'prune-one candidates) skips)))
(defun prune-one (statement)
  (let* ((*site* nil)
         (result (sync-apply (find-backend (stmt-backend statement)) statement nil))
         (pruned (make-result statement (if (eq (result-state result) :changed) :pruned
                                           (result-state result)) (result-detail result))))
    (remember pruned)
    pruned))
(defun prune-part (name declared)
  (handler-case (prune-backend name declared)
    (shtar-error (condition) (failed-part name condition))))
(defun prune-backend (name declared)
  (let* ((backend (find-backend name))
         (left (and (can-list-p backend) (can-revert-p backend)
                    (undeclared-statements name backend (gethash name declared)))))
    (when left
      (if (backend-parallel backend)
          (cons :skip (parallel-skip name left))
          (cons :left left)))))
(defun failed-part (name condition)
  (cons :failed (make-result (make-stmt name nil nil nil) :failed
                             (princ-to-string condition))))
(defun prune-scan (statements)
  "Values: statements to revert, and results for skipped or failed backends."
  (let* ((declared (declared-table statements))
         (parts (loop for name in (handler-case (apply #'append (reverse (layers (backend-names))))
                                    (backend-error () (reverse (backend-names))))
                      collect (prune-part name declared))))
    (values (loop for part in parts when (eq (car part) :left) append (cdr part))
            (loop for part in parts
                  when (member (car part) '(:skip :failed)) collect (cdr part)))))
(defun declared-table (statements)
  "Backend name -> the first arguments the file declares for it."
  (let ((table (make-hash-table :test 'equal)))
    (dolist (statement statements)
      (let ((args (stmt-args statement)))
        (when args
          (push (arg-string (first args))
                (gethash (stmt-backend statement) table)))))
    table))
(defun parallel-skip (name statements)
  (make-result
   (make-stmt name nil nil nil) :skipped
   (format nil "backend is :parallel, so --prune leaves its undeclared items for you: ~{~a~^, ~}"
           (mapcar (lambda (s) (arg-string (first (stmt-args s)))) statements))))
(defun prune-items (backend)
  "What BACKEND provides, or NIL when a :run script has no list action."
  (if (or (backend-list backend) (backend-lisp backend))
      (items backend)
      (handler-case (items backend) (run-error () nil))))
(defun undeclared-statements (name backend declared)
  (let ((covered (covered-items backend declared)))
    (loop for item in (prune-items backend)
          for statement = (make-stmt name (list item) t nil)
          unless (or (covered-p item declared covered)
                     (not (applies-p backend statement)))
            collect statement)))
(defun covered-p (item declared covered)
  "Is ITEM declared, or does the backend's :covers say a declaration already covers it?"
  (or (member item covered :test #'same-name-p)
      (some (lambda (wanted) (same-name-p wanted item)) declared)))
