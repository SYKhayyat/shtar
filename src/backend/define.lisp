(in-package :shtar.backend)

(defmacro defbackend (name &body keys)
  "Declare a backend. The shape of the whole tool: a name, and what to run.

  (defbackend apt :check \"dpkg -s {1}\" :apply \"sudo apt-get install -y {1}\")
  (defbackend apt :run \"apt-dispatch\")

Every value is taken literally, not evaluated: a backend is data, and `:after
(first)' must mean the backend called FIRST even when FIRST is also a Lisp
function. Use ~ or a variable in the *config*, not here."
  `(register ',name ,@(checked-keys name keys)))

(defun checked-keys (name keys)
  "KEYS as value arguments, after refusing a key with no value or a name no
backend knows."
  (unless (evenp (length keys))
    (fail 'backend-error "defbackend ~s has a key with no value: ~s"
          name (car (last keys))))
  (check-key-names name keys)
  (key-arguments keys))

(defun key-arguments (keys)
  "The key list of a backend form, every value literal but :lisp, which is code."
  (loop for (key value) on keys by #'cddr
        append (list key (if (eq key :lisp) value `',value))))
