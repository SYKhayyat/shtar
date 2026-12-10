;;;; statement.lisp -- what the config asked for.

(in-package :shtar.statement)

;;; A statement is a backend name, the arguments it was given, and the site it
;;; came from. That is all the tool ever knows about your file.
(defstruct (stmt (:constructor make-stmt (backend args inverted site)))
  (backend "" :read-only t)
  (args nil :read-only t)
  (inverted nil)          ; set by (absent ...)
  (site nil :read-only t))

;;; Statements are recorded, never executed, while the config is being read.
;;; That is why `shtar check`, `shtar emit` and `shtar sync` share one reader:
;;; evaluating the file has no effect on the machine, ever.
(defvar *statements* '())

(defun record (backend args)
  (let ((st (make-stmt backend args nil *site*)))
    (push st *statements*)
    st))

(defun statements ()
  "The statements read so far, in file order. Available in the config file."
  (reverse *statements*))
(defun clear-statements () (setf *statements* '()))

(defun short (x &optional (n 80))
  "A form, printed no longer than N characters, for error messages."
  (let ((s (prin1-to-string x)))
    (if (> (length s) n)
        (concatenate 'string (subseq s 0 n) " ...")
        s)))

(defun verb-symbol (name)
  "The symbol a config file calls to declare NAME.
A backend called `list' takes LIST in the config file and shadows CL's, which is
the user's choice to make and not the tool's to forbid."
  (let* ((n (string-upcase (string name)))
         (found (find-symbol n :shtar-user)))
    (when (and found (eq (symbol-package found) (find-package :cl)))
      (shadow n :shtar-user)
      (format *error-output*
              "shtar: backend ~(~a~) takes the name ~a inside the config, hiding CL's ~a there -- write CL:~(~a~) when you mean the function.~%"
              n n n n))
    (intern n :shtar-user)))

(defun define-verb! (name)
  "Make (NAME arg...) callable in the config file. Adds no syntax: a verb is a
function, so `dolist`, `when`, `mapcar` and your own `defun`s all work around it."
  (let* ((sym (verb-symbol name))
         (key (string-downcase (string name))))
    (setf (symbol-function sym)
          (lambda (&rest args) (record key args)))
    (setf (documentation sym 'function)
          (format nil "Declare a statement for backend ~s: (~a ARG...). Returns the statement; wrap it in ABSENT to invert it."
                  key key))
    sym))
