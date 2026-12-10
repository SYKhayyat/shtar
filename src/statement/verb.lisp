;;;; A verb is a function in the config package: it adds no syntax.

(in-package :shtar.statement)

(defun verb-symbol (name)
  "The symbol a config file calls to declare NAME. A backend called `list' takes
LIST there, shielding CL's, which is the user's call to make."
  (let* ((upname (string-upcase (string name)))
         (found (find-symbol upname :shtar-user)))
    (when (cl-symbol-p found) (shadow-verb upname))
    (intern upname :shtar-user)))

(defun cl-symbol-p (symbol)
  (and symbol (eq (symbol-package symbol) (find-package :cl))))

(defun shadow-verb (upname)
  (shadow upname :shtar-user)
  (format *error-output*
          "shtar: backend ~(~a~) takes the name ~a inside the config, hiding CL's ~a there -- write CL:~(~a~) when you mean the function.~%"
          upname upname upname upname))

(defun define-verb! (name)
  "Make (NAME arg...) callable in the config file. Adds no syntax: a verb is a
function, so `dolist`, `when`, `mapcar` and your own `defun`s all work around it."
  (let* ((symbol (verb-symbol name))
         (key (string-downcase (string name))))
    (setf (symbol-function symbol) (lambda (&rest args) (record key args)))
    (document-verb symbol key)
    symbol))

(defun document-verb (symbol key)
  (setf (documentation symbol 'function)
        (format nil "Declare a statement for backend ~s: (~a ARG...). Returns the statement; wrap it in ABSENT to invert it."
                key key)))
