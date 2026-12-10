(in-package :shtar.text)

(defun expand (template args)
  "Replace {} / {*} (all arguments, space separated) and {1}{2}... in TEMPLATE.
A brace after $ is the shell's -- ${HOME}, ${Version}, ${X:-default} -- and is
left alone, so a template can be real shell."
  (let ((args (mapcar #'arg-string args)))
    (with-output-to-string (out)
      (loop with index = 0
            while (< index (length template))
            do (setf index (expand-at out template index args))))))

(defun expand-at (out template index args)
  "Write the text at INDEX to OUT, and return the index after it."
  (let ((close (placeholder-close template index)))
    (if close
        (progn (princ (placeholder-value (subseq template (1+ index) close) args) out)
               (1+ close))
        (progn (princ (char template index) out)
               (1+ index)))))

(defun placeholder-close (template index)
  "Where the placeholder opening at INDEX ends, or NIL when that brace is literal."
  (when (and (char= (char template index) #\{)
             (not (and (plusp index) (char= (char template (1- index)) #\$))))
    (position #\} template :start (1+ index))))
