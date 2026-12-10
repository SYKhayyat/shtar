;;;; engine.lisp -- check / sync / emit / prune / adopt, expressed over statements.

(in-package :shtar.engine)

(defstruct (result (:constructor make-result (stmt state detail)))
  (stmt nil :read-only t)
  (state :ok)
  (detail nil))

(defvar *jobs* nil "Cap on concurrent backend threads. NIL means no cap.")

(defun indexed (statements)
  (loop for statement in statements for i from 0 collect (cons i statement)))

(defun groups-of (pairs)
  "Group (index . statement) pairs by backend, first-appearance order preserved.
The group is the unit of a thread, which is what makes `apt' serial against
itself and parallel against `cargo' -- the lock that breaks is always a
backend's own lock."
  (let ((order '())
        (table (make-hash-table :test 'equal)))
    (dolist (pair pairs)
      (let ((name (stmt-backend (cdr pair))))
        (unless (gethash name table)
          (push name order)
          (setf (gethash name table) '()))
        (push pair (gethash name table))))
    (mapcar (lambda (name) (cons name (nreverse (gethash name table))))
            (nreverse order))))

(defun layers-of (statements)
  "Layers of groups: :after is honored between backends, and a :parallel backend
is split so each of its statements gets its own thread."
  (let* ((groups (groups-of (indexed statements)))
         (table (make-hash-table :test 'equal)))
    (dolist (group groups)
      (setf (gethash (car group) table) group))
    (mapcar
     (lambda (layer)
       (loop for name in layer
             append (let ((group (gethash name table)))
                      (if (backend-parallel (find-backend name))
                          (mapcar (lambda (pair) (cons name (list pair))) (cdr group))
                          (list group)))))
     (layers (mapcar #'car groups)))))

(defun run-phases (statements worker)
  "Run WORKER per group, layer by layer, and return the results in file order."
  (let ((collected '()))
    (dolist (layer (layers-of statements))
      (dolist (per-group (over-groups layer worker :jobs *jobs*))
        (setf collected (append collected per-group))))
    (mapcar #'cdr (stable-sort collected #'< :key #'car))))

;;; --- check ---------------------------------------------------------------

(defun check-group (group)
  (mapcar (lambda (pair)
            (let* ((statement (cdr pair))
                   (*site* (stmt-site statement)))
              (handler-case
              (cons (car pair)
                    (make-result statement
                                 (case (probe statement)
                                   (:satisfied :ok)
                                   (:missing :missing)
                                   (t :unknown))
                                 nil))
                (shtar-error (e) (cons (car pair) (make-result statement :failed (princ-to-string e)))))))
          (cdr group)))

(defun check-all (statements)
  (run-phases statements #'check-group))

;;; --- sync ----------------------------------------------------------------

(defun sync-one (index statement)
  (let ((*site* (stmt-site statement)))
    (handler-case
        (if (eq (probe statement) :satisfied)
            (cons index (make-result statement :ok nil))
            (multiple-value-bind (state detail) (enact statement)
              (cons index (make-result statement state detail))))
      (shtar-error (e) (cons index (make-result statement :failed (princ-to-string e)))))))

(defun once-group (backend pairs)
  "A :once backend is asked once for its whole group: batch installs, a generated
config file, an atomic ruleset. One process, one exit code, reported per line."
  (let* ((statements (mapcar #'cdr pairs))
         (args (apply #'append (mapcar #'stmt-args statements)))
         (inverted (stmt-inverted (first statements)))
         (check (command-for backend :check args))
         (clean (and check (succeeded (nth-value 1 (run-sh check)))))
         (satisfied (if inverted (not clean) clean))
         (command (command-for backend (if inverted :revert :apply) args)))
    (cond
      (satisfied (mapcar (lambda (pair) (cons (car pair) (make-result (cdr pair) :ok nil))) pairs))
      ((null command)
       (mapcar (lambda (pair)
                 (cons (car pair) (make-result (cdr pair) :drift "no command for this action")))
               pairs))
      (t (multiple-value-bind (output code) (run-sh command)
           (declare (ignore output))
           (let ((state (if (succeeded code) :changed :failed))
                 (detail (format nil "one call for ~a statement~:p: ~a"
                                 (length pairs) command)))
             (loop for pair in pairs for i from 0
                   collect (cons (car pair)
                                 (make-result (cdr pair)
                                              (if (zerop i) state :ok)
                                              (if (zerop i) detail nil))))))))))

(defun sync-group (group)
  (let ((backend (find-backend (car group))))
    (if (backend-once backend)
        (once-group backend (cdr group))
        (mapcar (lambda (pair) (sync-one (car pair) (cdr pair))) (cdr group)))))

(defun sync-all (statements &key prune)
  (let ((results (run-phases statements #'sync-group)))
    (if prune (append results (prune statements)) results)))

;;; --- prune ---------------------------------------------------------------

(defun declared-items (pairs)
  (loop for pair in pairs
        for args = (stmt-args (cdr pair))
        when args collect (arg-string (first args))))

(defun prune (statements)
  "Remove what a :list backend provides and the config no longer declares.
Only backends that can both list and revert take part."
  (let ((out '()))
    (dolist (group (groups-of (indexed statements)))
      (let* ((name (car group))
             (backend (find-backend name)))
        (when (and (backend-list backend)
                   (or (backend-revert backend) (backend-run backend))
                   (not (backend-parallel backend))
                   (not (backend-once backend)))
          (let ((declared (declared-items (cdr group)))
                (present (items backend)))
            (dolist (item present)
              (unless (member item declared :test #'string=)
                (let ((*site* nil)
                      (synthetic (make-stmt name (list item) t nil)))
                  (multiple-value-bind (state detail) (enact synthetic)
                    (push (make-result synthetic
                                       (if (eq state :changed) :pruned state)
                                       detail)
                          out)))))))))
    (nreverse out)))

;;; --- emit ----------------------------------------------------------------

(defun emit-block (out backend args inverted label)
  (let* ((check (command-for backend :check args))
         (action (if inverted :revert :apply))
         (command (command-for backend action args)))
    (format out "~%;; ~a  (~a)~%" label
            (if inverted "must be absent" "must be present"))
    (cond
      ((null command)
       (format out "echo 'no ~(~a~) command in backend ~a' >&2~%" action (backend-name backend)))
      ((null check) (format out "~a~%" command))
      (inverted (format out "if ~a >/dev/null 2>&1; then ~a; fi~%" check command))
      (t (format out "if ! { ~a ; } >/dev/null 2>&1; then ~a; fi~%" check command)))))

(defun emit-sh (statements)
  "The same run, as a shell script. One code path decides what to run; this only
prints it, which is why reading the output is half of trusting the tool. A :once
backend prints one block for its whole group, because that is what sync does."
  (with-output-to-string (out)
    (format out "#!/bin/sh~%;; generated by shtar emit sh~%")
    (let ((budget '()))
      (dolist (statement statements)
        (let* ((name (stmt-backend statement))
               (backend (find-backend name))
               (inverted (stmt-inverted statement)))
          (cond
            ((not (backend-once backend))
             (emit-block out backend (stmt-args statement) inverted
                         (format nil "~a ~a" name
                                 (join-args (mapcar #'arg-string (stmt-args statement))))))
            ((member name budget :test #'string=) nil)
            (t (push name budget)
               (let* ((group (remove-if-not
                              (lambda (s) (string= (stmt-backend s) name)) statements))
                      (args (apply #'append (mapcar #'stmt-args group))))
                 (emit-block out backend args inverted
                             (format nil "~a, all ~a statements in one call" name
                                     (length group)))))))))))

;;; --- adopt ---------------------------------------------------------------

(defun adopt (name)
  "Print the statements that would declare what a :list backend already provides.
The way in: adopt a machine, then delete what you did not want."
  (let* ((backend (find-backend name))
         (present (items backend)))
    (unless present
      (fail 'backend-error "backend ~s cannot list what it provides, so there is nothing to adopt"
            name))
    (with-output-to-string (out)
      (dolist (item present)
        (format out "(~a ~s)~%" (backend-name backend) item)))))
