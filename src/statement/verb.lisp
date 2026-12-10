;;;; A verb is a function in the config package: it adds no syntax.

(in-package :shtar.statement)

(defun verb-symbol (name)
  "The symbol a config file calls to declare NAME.
A backend called `list' takes LIST in the config file and shadows CL's, which is
the user's choice to make and not the tool's to forbid."
  (let* ((upname (string-upcase (string name)))
         (found (find-symbol upname :shtar-user)))
    (when (and found (eq (symbol-package found) (find-package :cl)))
      (shadow upname :shtar-user)
      (format *error-output*
              "shtar: backend ~(~a~) takes the name ~a inside the config, hiding CL's ~a there -- write CL:~(~a~) when you mean the function.~%"
              upname upname upname upname))
    (intern upname :shtar-user)))

(defun define-verb! (name)
  "Make (NAME arg...) callable in the config file. Adds no syntax: a verb is a
function, so `dolist`, `when`, `mapcar` and your own `defun`s all work around it."
  (let* ((symbol (verb-symbol name))
         (key (string-downcase (string name))))
    (setf (symbol-function symbol)
          (lambda (&rest args) (record key args)))
    (setf (documentation symbol 'function)
          (format nil "Declare a statement for backend ~s: (~a ARG...). Returns the statement; wrap it in ABSENT to invert it."
                  key key))
    symbol))
