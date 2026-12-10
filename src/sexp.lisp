;;;; sexp.lisp -- text in, evaluated forms out, every form carrying file:line.

(in-package :shtar.sexp)

(defvar *include-stack* '()
  "Files being read, innermost newest. Used for messages and cycle detection.")

(defun slurp (path)
  (handler-case
      (with-open-file (in path :external-format :utf-8)
        (let ((s (make-string (file-length in))))
          (subseq s 0 (read-sequence s in))))
    (error (e)
      (fail 'config-error "cannot read ~a: ~a" path e))))

(defun line-at (text position)
  "1-based line number of a character offset."
  (1+ (count #\Newline text :end (min position (length text)))))

(defun short-form (form)
  (let ((s (prin1-to-string form)))
    (if (> (length s) 100) (concatenate 'string (subseq s 0 100) " ...") s)))

(defun hint (condition)
  "The mistake a new author actually makes, worded where they are looking.
A verb is a function, so its arguments are evaluated -- a literal name wants a
quote, a string, or a variable that holds one."
  (typecase condition
    (unbound-variable
     (let ((name (symbol-name (cell-error-name condition))))
       (format nil "a verb is a function, so its arguments are evaluated: quote it as '~(~a~), write \"~(~a~)\", or pass a variable holding it."
               name name)))
    (undefined-function
     (format nil "no backend defines ~(~a~). A backend is one file in the backend directory, holding a DEFBACKEND form."
             (cell-error-name condition)))
    (t nil)))

(defun eval-form (form package site)
  (let ((*package* package)
        (*site* site))
    (handler-case (eval form)
      (shtar-error (e) (error e))
      (error (e)
        (fail 'config-error "~a~%    ~a~@[~%    ~a~]"
              (short-form form) e (hint e))))))

(defun read-and-eval-file (path)
  "Read PATH form by form and evaluate each in the config package.

Evaluating is the point: the config file is Common Lisp, so `if', `dolist',
`mapcar', `let', `defun' and `defmacro' work with no feature added. The verbs
only *record* what was asked for, so evaluating a file never touches the machine."
  (let ((text (slurp path))
        (package (find-package :shtar-user))
        (here (princ-to-string path)))
    (when (member here *include-stack* :test #'string=)
      (fail 'config-error "~a includes itself: ~{~a~^ -> ~}"
            here (reverse (cons here *include-stack*))))
    (push here *include-stack*)
    (unwind-protect
         (with-input-from-string (in text)
           (loop for position = (file-position in)
                 for site = (cons here (line-at text position))
                 for form = (let ((*package* package)
                                  (*site* site)
                                  (*read-eval* t))
                              (handler-case (read in nil :eof)
                                (error (e)
                                  (fail 'config-error "cannot read a form here: ~a" e))))
                 until (eq form :eof)
                 do (eval-form form package site)))
      (pop *include-stack*))))
