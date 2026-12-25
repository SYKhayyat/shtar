(in-package :shtar.engine)

(defun layers-of (statements)
  "Layers of groups: :after is honored between backends, and a :parallel backend
is split so each of its statements gets its own thread."
  (let* ((groups (groups-of (indexed statements)))
         (table (group-table groups)))
    (mapcar (lambda (layer) (group-layer layer table))
            (layers (mapcar #'car groups)))))

(defun group-table (groups)
  (let ((table (make-hash-table :test 'equal)))
    (dolist (group groups) (setf (gethash (car group) table) group))
    table))

(defun group-layer (layer table)
  "The groups named in LAYER, each split when its backend is :parallel."
  (loop for name in layer
        append (let ((group (gethash name table)))
                 (if (backend-parallel (find-backend name))
                     (mapcar (lambda (pair) (cons name (list pair))) (cdr group))
                     (list group)))))

(defun run-phases (statements worker &key reverse)
  "Run WORKER per group, layer by layer, and return the results in file order.
REVERSE runs the layers last first: taking things out goes the other way from
putting them in, so a cargo package goes before the toolchain it needs."
  (let ((collected '()))
    (dolist (layer (ordered-layers (layers-of statements) reverse))
      (dolist (per-group (over-groups layer (lambda (group) (guarded-group group worker))))
        (setf collected (append collected per-group))))
    (mapcar #'cdr (stable-sort collected #'< :key #'car))))

(defun guarded-group (group worker)
  "Run WORKER on GROUP; a mistake in it fails that group's statements, not the run."
  (handler-case (funcall worker group)
    (sb-sys:interactive-interrupt (condition) (error condition))
    (serious-condition (condition)
      (failed-pairs (cdr group) condition))))

(defun failed-pairs (pairs condition)
  "One failed result per (INDEX . STATEMENT) in PAIRS, naming CONDITION."
  (mapcar (lambda (pair)
            (cons (car pair)
                  (make-result (cdr pair) :failed (princ-to-string condition))))
          pairs))

(defun ordered-layers (layers reverse)
  (if reverse (reverse layers) layers))
