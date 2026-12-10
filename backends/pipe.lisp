;;;; pipe -- THE CANONICAL FORM, in one line.
;;;;
;;;; The four :check/:apply/:revert/:list keys are sugar: the tool fills in a
;;;; template for you. This is what they compile to. `:run' names a command that
;;;; receives the action word and the arguments:
;;;;
;;;;   pipe check NAME     exit 0 means satisfied
;;;;   pipe apply NAME     make it so
;;;;   pipe revert NAME    make it not so
;;;;   pipe list           one item per line, everything it provides
;;;;
;;;; Anything can be a backend: a shell script, a binary, a wrapper around curl.
;;;; SHTAR_DIR and SHTAR_BACKEND_DIR are in every backend's environment, so a
;;;; backend script can find itself.

(defbackend pipe
  :run "sh \"$SHTAR_BACKEND_DIR/pipe.sh\"")
