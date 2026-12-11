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

(defun eval-form (form package site)
  "Evaluate FORM in PACKAGE with SITE, turning any mistake into a config error."
  (let ((*package* package)
        (*site* site))
    (handler-case (eval form)
      (shtar-error (condition) (error condition))
      (error (condition)
        (fail 'config-error "~a~%    ~a~@[~%    ~a~]"
              (short form 100) condition (hint condition))))))
