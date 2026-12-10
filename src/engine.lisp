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

;;; --- policies: the opinions the engine would otherwise hold --------------

(defun policy-function (backend designator what)
  "DESIGNATOR as a function, or a config error naming the backend and the policy.
A policy is a function *the config defines*, so the tool never guesses what your
opinion is -- it asks it."
  (cond
    ((null designator) nil)
    ((functionp designator) designator)
    ((and (symbolp designator) (fboundp designator)) (symbol-function designator))
    (t (fail 'config-error
             "backend ~s names ~s for ~(~a~), but the config defines no such function"
             (backend-name backend) designator what))))

(defun applies-p (backend statement)
  "Whether :when says this statement belongs on this machine, now."
  (let ((decide (policy-function backend (backend-when backend) :when)))
    (or (null decide) (and (funcall decide statement) t))))

(defun stop-requested-p (backend statement result)
  "Whether :on-failure says to leave the rest of this backend alone."
  (let ((decide (policy-function backend (backend-on-failure backend) :on-failure)))
    (and decide (eq :stop (funcall decide statement result)))))

;;; --- check ---------------------------------------------------------------

(defun check-group (group)
  (mapcar (lambda (pair)
            (let* ((statement (cdr pair))
                   (backend (find-backend (stmt-backend statement)))
                   (*site* (stmt-site statement)))
              (handler-case
              (cons (car pair)
                    (make-result statement
                                 (cond
                                   ((not (applies-p backend statement)) :skipped)
                                   (t (case (probe statement)
                                        (:satisfied :ok)
                                        (:missing :missing)
                                        (t :unknown))))
                                 nil))
                (shtar-error (e) (cons (car pair) (make-result statement :failed (princ-to-string e)))))))
          (cdr group)))

(defun check-all (statements)
  (run-phases statements #'check-group))

;;; --- sync ----------------------------------------------------------------

(defun attempt-with-retry (index statement backend)
  "Apply, and apply again while :retry allows it and the failure looks retryable
(a backend's own command failed, not a config error)."
  (let ((attempts (1+ (or (backend-retry backend) 0)))
        (attempt 0)
        (state :failed)
        (detail nil))
    (loop
      (incf attempt)
      (multiple-value-setq (state detail) (enact statement))
      (when (or (not (eq state :failed)) (>= attempt attempts)) (return)))
    (cond
      ((eq state :changed)
       (run-hooks :statement-changed statement detail)
       (cons index (make-result statement :changed
                                (if (> attempt 1)
                                    (format nil "~a (attempt ~a)" detail attempt)
                                    detail))))
      (t (run-hooks :statement-failed statement detail)
         (cons index (make-result statement state detail))))))

(defun sync-one (index statement)
  (let* ((*site* (stmt-site statement))
         (backend (find-backend (stmt-backend statement))))
    (handler-case
        (cond
          ((not (applies-p backend statement))
           (cons index (make-result statement :skipped "skipped: :when said not here")))
          ((eq (probe statement) :satisfied)
           (run-hooks :statement-ok statement)
           (cons index (make-result statement :ok nil)))
          (t (attempt-with-retry index statement backend)))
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
  "One backend's statements, in file order. :on-failure can end the group early;
what is left is reported as skipped rather than quietly dropped."
  (let ((backend (find-backend (car group))))
    (if (backend-once backend)
        (once-group backend (cdr group))
        (loop with stopped = nil
              for pair in (cdr group)
              for result = (if stopped
                               (cons (car pair)
                                     (make-result (cdr pair) :skipped
                                                  "not attempted: an earlier statement asked to stop"))
                               (sync-one (car pair) (cdr pair)))
              collect result
              when (and (not stopped)
                        (eq (result-state (cdr result)) :failed)
                        (stop-requested-p backend (cdr pair) (cdr result)))
                do (setf stopped t)))))

(defun sync-all (statements &key prune)
  (let ((results (run-phases statements #'sync-group)))
    (when prune (setf results (append results (prune statements))))
    (run-hooks :sync-finished results)
    results))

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
        (when (and (or (backend-list backend) (backend-lisp backend))
                   (or (backend-revert backend) (backend-run backend)
                       (backend-lisp backend))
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
