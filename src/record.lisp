;;;; record.lisp -- what shtar did to this machine, so it can undo exactly that.
;;;;
;;;; The config says what shall be. It cannot say what *used to* be, so without a
;;;; record, deleting a line can only mean "stop caring" -- never "take it back
;;;; out". The record is the smallest thing that closes that gap: one entry per
;;;; statement shtar made true, kept per config file, outside the config repo.
;;;;
;;;; It is the third thing in the tool that cannot be written in a config without
;;;; getting it subtly wrong (sh and sexp are the other two): it must survive a
;;;; crash half way through a write, and it must never claim something shtar did
;;;; not install, because the claim is what licenses a removal.
;;;;
;;;; An entry is a plist, so a reader in a config needs no accessors:
;;;;
;;;;   (:backend "apt" :args ("ripgrep") :owned t :lock "14.1.0-1")
;;;;
;;;; :owned    shtar applied it, so shtar may revert it when its line goes away.
;;;;           Something already true when first declared is never owned.
;;;; :lock     what the backend's :lock said it resolved to -- only for a backend
;;;;           that has a :lock. A version, a commit, a checksum: the backend's word.

(in-package :shtar.record)

(defvar *record-path* nil
  "The record file, or NIL when this run keeps no record (--no-record, or a
config read from standard input, which has no identity to file entries under).")

(defvar *record-key* nil
  "Which config the entries belong to: its absolute path. One machine, several
configs, and syncing one must never revert what another installed.")

(defun recording-p () (and *record-path* *record-key* t))

;;; --- identity ------------------------------------------------------------

(defun statement-key (statement)
  "What makes two statements the same thing: backend and argument text.
(apt 'ripgrep) and (apt \"ripgrep\") are one package, so both are text here."
  (cons (stmt-backend statement) (mapcar #'arg-string (stmt-args statement))))

(defun entry-key (entry)
  (cons (getf entry :backend) (getf entry :args)))

(defun make-entry (statement &key owned lock)
  (append (list :backend (stmt-backend statement)
                :args (mapcar #'arg-string (stmt-args statement)))
          (when owned (list :owned t))
          (when lock (list :lock lock))))

(defun entry-statement (entry)
  "An entry as the statement that would take it back out."
  (make-stmt (getf entry :backend) (copy-list (getf entry :args)) t nil))

;;; --- the file ------------------------------------------------------------
;;; One form per config: (:config "/abs/config.lisp" :entries (ENTRY ...)).
;;; Read with *read-eval* off: the record is data, and a planted #. in it must
;;; not run as code the next time shtar starts.

(defvar *generations* 5
  "How many earlier records are kept beside the record, as record.sexp.1 (the
newest) to .5. A rollback is a function over them; the tool only keeps them.")

(defun generation-path (n)
  (if (zerop n) *record-path* (format nil "~a.~d" (namestring *record-path*) n)))

(defun read-sections (&optional (path *record-path*))
  (if (not (probe-file path))
      '()
      (handler-case
          (with-open-file (in path :external-format :utf-8)
            (with-standard-io-syntax
              (let ((*read-eval* nil)
                    (*package* (find-package :shtar.record)))
                (loop for form = (read in nil in)
                      until (eq form in)
                      collect form))))
        (error (e)
          (fail 'run-error
                "the record at ~a cannot be read (~a). It is what lets shtar remove only what it installed, so shtar will not guess: fix or delete it, or run with --no-record."
                path e)))))

(defun write-sections (sections)
  "Write the whole record beside itself, then rename over it: a crash leaves the
old record or the new one, never half of either."
  (let* ((path (pathname *record-path*))
         (temporary (make-pathname :defaults path
                                   :type (format nil "~a.tmp" (or (pathname-type path) "")))))
    (ensure-directories-exist path)
    (when (probe-file path)                ; the old record becomes generation 1
      (loop for n from *generations* above 1
            when (probe-file (generation-path (1- n)))
              do (rename-file (generation-path (1- n)) (generation-path n)))
      (when (plusp *generations*)
        (with-open-file (in path :element-type '(unsigned-byte 8))
          (with-open-file (out (generation-path 1) :direction :output :if-exists :supersede
                                                   :element-type '(unsigned-byte 8))
            (let ((bytes (make-array (file-length in) :element-type '(unsigned-byte 8))))
              (write-sequence bytes out :end (read-sequence bytes in)))))))
    (with-open-file (out temporary :direction :output :if-exists :supersede
                                   :external-format :utf-8)
      (with-standard-io-syntax
        ;; not readably: that prints a base-string as #A(...). Plain ~s of strings,
        ;; keywords and T is already exactly what READ gives back.
        (let ((*print-readably* nil)
              (*package* (find-package :shtar.record)))
          (format out ";;;; shtar record -- what shtar installed, per config. Data, not config.~%")
          (dolist (section sections)
            (format out "~%(:config ~s~%:entries (" (getf section :config))
            (dolist (entry (getf section :entries))
              (format out "~%  ~s" entry))
            (format out "))~%")))))
    (rename-file temporary path)))

(defun record-entries (&optional (generation 0))
  "This config's entries, as plists. NIL when nothing is recorded or the run keeps
no record. Available in the config, so a report or a lockfile export is a function
you write over it. GENERATION 1 is the record before the last change, and so on."
  (when (and (recording-p) (probe-file (generation-path generation)))
    (copy-list (getf (find *record-key* (read-sections (generation-path generation))
                           :key (lambda (s) (getf s :config)) :test #'equal)
                     :entries))))

(defun save-entries (entries)
  "Replace this config's entries; every other config's are kept as they were."
  (when (and (recording-p) (not (equal entries (record-entries))))
    (let ((others (remove *record-key* (read-sections)
                          :key (lambda (s) (getf s :config)) :test #'equal)))
      (write-sections (if entries
                          (append others (list (list :config *record-key* :entries entries)))
                          others)))))

;;; --- one writer at a time ------------------------------------------------
;;; A scheduled sync and a hand-run one must not both read the record, both
;;; install, and have the slower one write over the faster one's entries. flock
;;; on a file beside the record: the kernel drops it when the process dies, so a
;;; crash never leaves a stale lock behind for a person to find and delete.

(defun record-generations ()
  "The earlier records that exist, as the numbers RECORD-ENTRIES takes."
  (when (recording-p)
    (loop for n from 1 to *generations* when (probe-file (generation-path n)) collect n)))

#-win32
(defun flock (fd operation)
  (sb-alien:alien-funcall
   (sb-alien:extern-alien "flock" (function sb-alien:int sb-alien:int sb-alien:int))
   fd operation))

(defun call-with-record-held (function)
  (if (not (recording-p))
      (funcall function)
      (let ((path (format nil "~a.lock" (namestring *record-path*))))
        (ensure-directories-exist path)
        #-win32
        (with-open-file (lock path :direction :output :if-exists :append
                                   :if-does-not-exist :create)
          (unless (zerop (flock (sb-sys:fd-stream-fd lock) 6)) ; LOCK_EX | LOCK_NB
            (fail 'run-error
                  "another shtar is changing this machine (~a is held). Wait for it, or run with --no-record."
                  path))
          (funcall function))           ; closing the file releases the lock
        ;; No flock on Windows: the file existing is the lock, so a crash can
        ;; leave it behind, and the message says what to do about that.
        #+win32
        (let ((lock (open path :direction :output :if-exists nil :if-does-not-exist :create)))
          (unless lock
            (fail 'run-error
                  "~a exists: another shtar is changing this machine, or one crashed. If none is running, delete it."
                  path))
          (close lock)
          (unwind-protect (funcall function) (delete-file path))))))

(defmacro with-record-held (&body body)
  "Run BODY as the only shtar that may change the record."
  `(call-with-record-held (lambda () ,@body)))

;;; --- letting go without removing -----------------------------------------

(defun spoken-key (backend args)
  "BACKEND ARGS as typed in a shell or a config, as the key the record uses."
  (cons (string-downcase (string backend))
        (mapcar (lambda (a) (if (stringp a) a (string-downcase (string a)))) args)))

(defun forget (backend &rest args)
  "Drop BACKEND ARGS from this config's record without reverting it: what was
installed stays installed, and deleting its line no longer takes it out. From
the shell: shtar forget apt ripgrep. Returns a line saying what happened."
  (unless (recording-p)
    (fail 'config-error "forget needs a record, and this run keeps none"))
  (with-record-held
    (let* ((key (spoken-key backend args))
           (entries (record-entries))
           (kept (remove key entries :key #'entry-key :test #'equal)))
      (cond ((= (length kept) (length entries))
             (format nil "nothing recorded for ~{~a~^ ~}" key))
            (t (save-entries kept)
               (format nil "forgot ~{~a~^ ~}: left installed, no longer shtar's to remove" key))))))

(defun claim (backend &rest args)
  "The other direction: record BACKEND ARGS as shtar's, so deleting its line
removes it -- for what you installed by hand and now want managed as if shtar
had. Nothing is checked or installed; the claim is your word. From the shell:
shtar claim apt ripgrep. A config can claim what ADOPT finds."
  (unless (recording-p)
    (fail 'config-error "claim needs a record, and this run keeps none"))
  (with-record-held
    (let* ((key (spoken-key backend args))
           (entries (record-entries))
           (old (find key entries :key #'entry-key :test #'equal))
           (entry (append (list :backend (car key) :args (cdr key) :owned t)
                          (and (getf old :lock) (list :lock (getf old :lock))))))
      (save-entries (if old
                        (substitute entry old entries)
                        (append entries (list entry))))
      (format nil "claimed ~{~a~^ ~}: deleting its line will remove it" key))))

;;; --- what the file no longer says ---------------------------------------

(defun orphans (statements &optional (entries (record-entries)))
  "Owned entries whose statement is gone from the file. Only these are ever
removed for being absent: the record is a list of what shtar did, not of what
the machine has."
  (let ((declared (make-hash-table :test 'equal)))
    (dolist (statement statements)
      (setf (gethash (statement-key statement) declared) t))
    (remove-if (lambda (entry)
                 (or (not (getf entry :owned))
                     (gethash (entry-key entry) declared)))
               entries)))

(defun orphan-statements (statements)
  "The orphans whose backend still exists, as statements that revert them."
  (loop for entry in (orphans statements)
        when (member (getf entry :backend) (backend-names) :test #'string=)
          collect (entry-statement entry)))

;;; The config language gets the reader. Writing stays with the tool.
(eval-when (:load-toplevel :execute)
  (import '(record-entries record-generations forget claim) (find-package :shtar-user)))
