;;;; engine.lisp -- check / sync / emit / prune / adopt, expressed over statements.

(in-package :shtar.engine)

(defstruct (result (:constructor make-result (stmt state detail &optional lock)))
  (stmt nil :read-only t)
  (state :ok)
  (detail nil)
  (lock nil))                  ; what the backend's :lock said, when it has one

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

(defun run-phases (statements worker &key reverse)
  "Run WORKER per group, layer by layer, and return the results in file order.
REVERSE runs the layers last first: taking things out goes the other way from
putting them in, so a cargo package goes before the toolchain it needs."
  (let ((collected '()))
    (dolist (layer (if reverse (reverse (layers-of statements)) (layers-of statements)))
      (dolist (per-group (over-groups layer worker))
        (setf collected (append collected per-group))))
    (mapcar #'cdr (stable-sort collected #'< :key #'car))))

;;; --- policies: the opinions the engine would otherwise hold --------------

(defun policy-function (backend designator what)
  "DESIGNATOR as a function, or a config error naming the backend and the policy.
A policy is a function *the config defines*, so the tool never guesses what your
opinion is -- it asks it. A symbol is resolved here, at call time, so redefining
it in the config takes effect on the next run."
  (resolve-function designator what (backend-name backend)))

(defun applies-p (backend statement)
  "Whether :when says this statement belongs on this machine, now."
  (let ((decide (policy-function backend (backend-when backend) :when)))
    (or (null decide) (and (funcall decide statement) t))))

(defun stop-requested-p (backend statement result)
  "Whether :on-failure says to leave the rest of this backend alone."
  (let ((decide (policy-function backend (backend-on-failure backend) :on-failure)))
    (and decide (eq :stop (funcall decide statement result)))))

;;; --- the record, as the engine sees it ------------------------------------

(defun entry-table (entries)
  (let ((table (make-hash-table :test 'equal)))
    (dolist (entry entries) (setf (gethash (entry-key entry) table) entry))
    table))

(defun recorded-lock (table statement)
  (and table (getf (gethash (statement-key statement) table) :lock)))

(defun lock-drift (backend statement table)
  "(values current-lock drift-detail). Drift is the backend's :lock answering
differently from what the record holds -- a package upgraded under shtar, a
checkout moved. Without a recorded lock there is nothing to drift from."
  (when (and table (not (stmt-inverted statement)) (lock-capable-p backend))
    (let ((now (lock-of statement))
          (was (recorded-lock table statement)))
      (values now
              (when (and was now (string/= was now))
                (format nil "locked at ~a, now ~a" was now))))))

;;; --- check ---------------------------------------------------------------

(defun check-group (group table)
  (mapcar (lambda (pair)
            (let* ((statement (cdr pair))
                   (backend (find-backend (stmt-backend statement)))
                   (*site* (stmt-site statement)))
              (handler-case
                  (cons (car pair)
                        (cond
                          ((not (applies-p backend statement))
                           (make-result statement :skipped nil))
                          (t (case (probe statement)
                               (:satisfied
                                (multiple-value-bind (now drift) (lock-drift backend statement table)
                                  (if drift
                                      (make-result statement :drift drift now)
                                      (make-result statement :ok nil now))))
                               (:missing (make-result statement :missing nil))
                               (t (make-result statement :unknown nil))))))
                (shtar-error (e) (cons (car pair) (make-result statement :failed (princ-to-string e)))))))
          (cdr group)))

(defun check-orphans (statements entries)
  "An owned entry whose line is gone: still on the machine means sync will take
it out, and check says so now rather than letting sync surprise anyone."
  (loop for entry in (orphans statements entries)
        for statement = (entry-statement entry)
        for name = (getf entry :backend)
        collect (cond
                  ((not (member name (backend-names) :test #'string=))
                   (make-result statement :skipped
                                (format nil "no longer in the file, and backend ~s is gone, so it cannot be removed" name)))
                  (t (handler-case
                         (if (eq (probe statement) :satisfied)
                             (make-result statement :ok "no longer in the file, already gone")
                             (make-result statement :orphan "no longer in the file; sync will remove it"))
                       (shtar-error (e) (make-result statement :failed (princ-to-string e))))))))

(defun check-all (statements)
  (let* ((entries (record-entries))
         (table (and (recording-p) (entry-table entries))))
    (append (run-phases statements (lambda (group) (check-group group table)))
            (check-orphans statements entries))))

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

(defun sync-one (index statement table)
  (let* ((*site* (stmt-site statement))
         (*lock* (recorded-lock table statement))
         (backend (find-backend (stmt-backend statement))))
    (handler-case
        (cond
          ((not (applies-p backend statement))
           (cons index (make-result statement :skipped "skipped: :when said not here")))
          ((eq (probe statement) :satisfied)
           (run-hooks :statement-ok statement)
           (multiple-value-bind (now drift) (lock-drift backend statement table)
             (cons index (if drift
                             (make-result statement :drift
                                          (format nil "~a; the record now says ~a" drift now) now)
                             (make-result statement :ok nil now)))))
          (t (let ((pair (attempt-with-retry index statement backend)))
               (when (and table (eq (result-state (cdr pair)) :changed)
                          (not (stmt-inverted statement)))
                 (setf (result-lock (cdr pair)) (and (lock-capable-p backend)
                                                     (lock-of statement))))
               pair)))
      (shtar-error (e) (cons index (make-result statement :failed (princ-to-string e)))))))

(defun sync-group (group table)
  "One backend's statements, in file order. :on-failure can end the group early;
what is left is reported as skipped rather than quietly dropped."
  (let ((backend (find-backend (car group))))
    (loop with stopped = nil
          for pair in (cdr group)
          for result = (if stopped
                           (cons (car pair)
                                 (make-result (cdr pair) :skipped
                                              "not attempted: an earlier statement asked to stop"))
                           (sync-one (car pair) (cdr pair) table))
          collect result
          when (and (not stopped)
                    (eq (result-state (cdr result)) :failed)
                    (stop-requested-p backend (cdr pair) (cdr result)))
            do (setf stopped t))))

(defun remove-orphans (statements entries table)
  "Revert what shtar installed and the file no longer declares. Each goes through
the same path as an (absent ...) line -- :when, :retry, :on-failure, hooks -- so
removing by deletion and removing by ABSENT are one mechanism."
  (let ((runnable '()) (out '()))
    (dolist (entry (orphans statements entries))
      (let* ((statement (entry-statement entry))
             (name (getf entry :backend))
             (backend (and (member name (backend-names) :test #'string=)
                           (find-backend name))))
        (cond
          ((null backend)
           (push (make-result statement :skipped
                              (format nil "backend ~s is gone, so this cannot be removed; it stays in the record" name))
                 out))
          ((not (or (backend-revert backend) (backend-run backend) (backend-lisp backend)))
           (push (make-result statement :forgotten
                              (format nil "no longer in the file, and backend ~s cannot revert: left in place, dropped from the record" name))
                 out))
          (t (push statement runnable)))))
    (append (nreverse out)
            (mapcar (lambda (result)
                      (case (result-state result)
                        (:changed (make-result (result-stmt result) :pruned
                                               (format nil "no longer in the file: ~a" (result-detail result))))
                        (:ok (make-result (result-stmt result) :pruned "no longer in the file, and already gone"))
                        (t result)))
                    (run-phases (nreverse runnable)
                                (lambda (group) (sync-group group table))
                                :reverse t)))))

(defun next-entries (entries results)
  "The record after a run. An entry is written when shtar made a statement true,
kept while its line is in the file, refreshed when its lock is read, and dropped
when the statement is made untrue -- by ABSENT, by deletion or by --prune. A
failure changes nothing: what is not known is not forgotten."
  (let ((table (entry-table entries))
        (order (mapcar #'entry-key entries)))
    (flet ((put (key entry)
             (unless (gethash key table) (setf order (append order (list key))))
             (setf (gethash key table) entry)))
      (dolist (result results)
        (let* ((statement (result-stmt result))
               (key (statement-key statement))
               (old (gethash key table))
               (state (result-state result)))
          (cond
            ((eq state :forgotten) (remhash key table))
            ((and (stmt-inverted statement) (member state '(:ok :changed :pruned)))
             (remhash key table))
            ((stmt-inverted statement))
            ((eq state :changed)
             (put key (make-entry statement :owned t :lock (result-lock result))))
            ((and (member state '(:ok :drift)) (result-lock result))
             (put key (make-entry statement :owned (getf old :owned)
                                            :lock (result-lock result)))))))
      (loop for key in order
            for entry = (gethash key table)
            when entry collect entry))))

(defun sync-all (statements &key prune)
  (with-record-held (sync-all-held statements prune)))

(defun sync-all-held (statements prune)
  (when (hooks :before-sync)
    (let ((reason (ask-hooks :before-sync (plan statements prune))))
      (when reason (fail 'run-error "sync stopped before changing anything: ~a" reason))))
  (let* ((recording (recording-p))
         (entries (and recording (record-entries)))
         (table (and recording (entry-table entries)))
         (results (run-phases statements (lambda (group) (sync-group group table)))))
    (when recording
      (setf results (append results (remove-orphans statements entries table))))
    (when prune (setf results (append results (prune statements))))
    (when recording
      (handler-case (save-entries (next-entries entries results))
        (error (e)
          (format *error-output*
                  "shtar: the record could not be written (~a). What this run installed will not be removed when its line is.~%" e))))
    (run-hooks :sync-finished results)
    results))

;;; --- prune ---------------------------------------------------------------

(defun declared-items (pairs)
  (loop for pair in pairs
        for args = (stmt-args (cdr pair))
        when args collect (arg-string (first args))))

(defun prune-candidates (statements)
  "What a :list backend provides and the config no longer declares, as statements
that would remove it. Only backends that can both list and revert take part."
  (loop for group in (groups-of (indexed statements))
        for name = (car group)
        for backend = (find-backend name)
        when (and (or (backend-list backend) (backend-lisp backend))
                  (or (backend-revert backend) (backend-run backend) (backend-lisp backend))
                  (not (backend-parallel backend)))
          append (let ((declared (declared-items (cdr group))))
                   (loop for item in (items backend)
                         unless (member item declared :test #'string=)
                           collect (make-stmt name (list item) t nil)))))

(defun prune (statements)
  "Remove what a :list backend provides and the config no longer declares."
  (loop for synthetic in (prune-candidates statements)
        collect (let ((*site* nil))
                  (multiple-value-bind (state detail) (enact synthetic)
                    (make-result synthetic (if (eq state :changed) :pruned state) detail)))))

(defun plan (statements &optional prune)
  "What a sync would do, done to nothing: CHECK, plus what --prune would remove
as :orphan. A removal is an :orphan, or :missing on an inverted statement."
  (append (check-all statements)
          (when prune
            (mapcar (lambda (s) (make-result s :orphan "not in the file; --prune will remove it"))
                    (prune-candidates statements)))))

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
