(in-package :shtar.engine)

(defun prune (statements)
  "Remove what a :list backend provides and the config no longer declares."
  (mapcar #'prune-one (prune-candidates statements)))

(defun prune-one (statement)
  (let ((*site* nil))
    (multiple-value-bind (state detail) (enact statement)
      (let ((result (make-result statement (if (eq state :changed) :pruned state)
                                 detail)))
        (remember result)
        result))))

(defun prune-candidates (statements)
  "What a :list backend provides and the config no longer declares, as statements
that would remove it. Only backends that can both list and revert take part."
  (loop for group in (groups-of (indexed statements))
        for name = (car group)
        for backend = (find-backend name)
        when (prunable-p backend)
          append (undeclared-statements name backend (cdr group))))

(defun prunable-p (backend)
  (and (or (backend-list backend) (backend-lisp backend))
       (or (backend-revert backend) (backend-run backend) (backend-lisp backend))
       (not (backend-parallel backend))))

(defun undeclared-statements (name backend pairs)
  (let ((declared (declared-items pairs)))
    (loop for item in (items backend)
          unless (member item declared :test #'string=)
            collect (make-stmt name (list item) t nil))))

(defun declared-items (pairs)
  (loop for pair in pairs
        for args = (stmt-args (cdr pair))
        when args collect (arg-string (first args))))
