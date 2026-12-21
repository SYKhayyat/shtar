;;;; One form per config: (:config "/abs/config.lisp" :entries (ENTRY ...)).
;;;; Read with *read-eval* off: the record is data, and a planted #. in it must
;;;; not run as code the next time shtar starts. A file that is readable but not
;;;; the shape below is refused the same way a corrupt one is.

(in-package :shtar.record)

(defun read-sections (&optional (path *record-path*))
  (if (not (probe-file path))
      '()
      (let ((forms (read-forms path)))
        (validate-sections forms path)
        forms)))

(defun read-forms (path)
  "The forms in PATH, with recursion kept finite and *read-eval* off."
  (let ((text (read-text path)))
    (when (shtar.reader:too-deep-p text)
      (unreadable-record path "the forms nest deeper than shtar will read"))
    (handler-case (parse-forms text)
      (error (condition) (unreadable-record path (brief condition))))))

(defun read-text (path)
  "PATH as a string, or a clean refusal when it cannot be read."
  (when (record-directory-p path)
    (fail 'run-error
          "the record at ~a is a directory, not a file. Fix or delete it, or run with --no-record."
          path))
  (handler-case (shtar.reader:text-of-file path)
    (error (condition) (unreadable-record path (brief condition)))))

(defun record-directory-p (path)
  "Is PATH an existing directory?"
  (let ((found (probe-file path)))
    (and found (null (pathname-name found)))))

(defun parse-forms (text)
  (with-input-from-string (in text)
    (with-standard-io-syntax
      (let ((*read-eval* nil)
            (*package* (find-package :shtar.record)))
        (loop for form = (read in nil in)
              until (eq form in)
              collect form)))))

(defun validate-sections (sections path)
  "Refuse a record whose forms are not the sections and entries shtar writes."
  (unless (proper-list-p sections)
    (bad-shape path "the file is not a list of sections"))
  (dolist (section sections) (check-section section path)))

(defun check-section (section path)
  (unless (section-shape-p section)
    (bad-shape path (format nil "bad section ~s" (record-short section))))
  (dolist (entry (getf section :entries)) (check-entry entry path)))

(defun check-entry (entry path)
  (unless (entry-shape-p entry)
    (bad-shape path (format nil "bad entry ~s" (record-short entry)))))

(defun section-shape-p (section)
  (and (proper-list-p section)
       (evenp (length section))
       (stringp (getf section :config))
       (proper-list-p (getf section :entries))))

(defun entry-shape-p (entry)
  (and (proper-list-p entry)
       (evenp (length entry))
       (stringp (getf entry :backend))
       (string-list-p (getf entry :args))
       (lock-shape-p (getf entry :lock))))

(defun lock-shape-p (lock) (or (null lock) (stringp lock)))

(defun string-list-p (value)
  (and (proper-list-p value) (every #'stringp value)))

(defun proper-list-p (value)
  (loop while (consp value) do (setf value (cdr value))
        finally (return (null value))))

(defun record-short (value)
  "VALUE as a short printed string for an error message."
  (let ((text (princ-to-string value)))
    (subseq text 0 (min (length text) 40))))

(defun bad-shape (path reason)
  (fail 'run-error
        "the record at ~a is not the shape shtar writes (~a). It is what lets shtar remove only what it installed, so shtar will not guess: fix or delete it, or run with --no-record."
        path reason))

(defun unreadable-record (path condition)
  (fail 'run-error
        "the record at ~a cannot be read (~a). It is what lets shtar remove only what it installed, so shtar will not guess: fix or delete it, or run with --no-record."
        path (brief condition)))
