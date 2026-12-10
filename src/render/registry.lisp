(in-package :shtar.render)

(defvar *renderers* (make-hash-table :test 'equal)
  "Format name -> function of the statement list. Redefinition replaces: a config
evaluated twice must not accumulate two versions of the same renderer.")

(defun register-renderer (name function)
  (setf (gethash (string-downcase (string name)) *renderers*) function)
  (string-downcase (string name)))

(defun renderer-names ()
  (sort (loop for key being the hash-keys of *renderers* collect key) #'string<))

(defun renderer (format-name)
  (or (gethash (string-downcase (string format-name)) *renderers*)
      (fail 'config-error
            "emit cannot write ~s. It can write: ~{~a~^, ~}. A config file can add one with DEFRENDERER."
            format-name (renderer-names))))

(defun emit (statements format-name)
  (funcall (renderer format-name) statements))
