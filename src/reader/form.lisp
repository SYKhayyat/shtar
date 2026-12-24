(in-package :shtar.reader)
(defun line-at (text position &optional (from 0) (line 1))
  "The 1-based line number of POSITION, and where a later call may start counting.
Counting newlines from FROM, already known to be on LINE, keeps the whole file
to one pass: counting from the top for every form is a rescan per line, and a
thousand-line config pays for a million characters."
  (let ((end (min position (length text))))
    (values (+ line (count #\Newline text :start from :end end)) end)))
(defun line-tracker (text here)
  "A function of a character offset returning the site (HERE . line), counting
each character of TEXT once as the offsets advance."
  (let ((scanned 0) (line 1))
    (lambda (position)
      (multiple-value-setq (line scanned) (line-at text position scanned line))
      (cons here line))))
(defun form-start (text position)
  "The offset the reader would start a form from at or after POSITION: blanks and
comments skipped, so a site names the form's line, not the blank line before it."
  (let ((at (skip-blanks text position)))
    (loop (multiple-value-bind (next done) (skip-comment text at)
            (if done (return at) (setf at (skip-blanks text next)))))))
(defun skip-blanks (text at)
  (loop while (and (< at (length text)) (member (char text at) '(#\Space #\Tab #\Newline #\Return #\Page)
                                                 :test #'char=))
        do (incf at))
  at)
(defun skip-comment (text at)
  "AT past the comment starting there, or (values AT T) when it starts no comment."
  (let ((size (length text)))
    (cond ((>= at size) (values size t))
          ((char= (char text at) #\;)
           (values (or (position #\Newline text :start at) size) nil))
          ((and (< (1+ at) size) (char= (char text at) #\#) (char= (char text (1+ at)) #\|))
           (let ((end (search "|#" text :start2 (+ at 2))))
             (values (if end (+ end 2) size) nil)))
          (t (values at t)))))
(defun eval-form (form package site)
  "Evaluate FORM in PACKAGE with SITE, keeping stdout clean and compiler chatter quiet."
  (let ((*package* package) (*site* site)
        (*standard-output* *error-output*)
        (*compile-print* nil) (*compile-verbose* nil))
    (handler-bind ((style-warning #'muffle-warning))
      (eval-guarded form))))
(defun eval-guarded (form)
  (handler-case (eval form)
    (shtar-error (condition) (error condition))
    (sb-sys:interactive-interrupt (condition) (error condition))
    (serious-condition (condition)
      (fail 'config-error "~a~%    ~a~@[~%    ~a~]"
            (short form 100) condition (hint condition)))))
