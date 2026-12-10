(in-package :shtar.reader)

(defun line-at (text position)
  "1-based line number of a character offset."
  (1+ (count #\Newline text :end (min position (length text)))))

(defun eval-form (form package site)
  "Evaluate FORM in PACKAGE with SITE, turning any mistake into a config error."
  (let ((*package* package)
        (*site* site))
    (handler-case (eval form)
      (shtar-error (condition) (error condition))
      (error (condition)
        (fail 'config-error "~a~%    ~a~@[~%    ~a~]"
              (short form 100) condition (hint condition))))))
