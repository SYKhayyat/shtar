(in-package :shtar.text)

(defun expand (template args)
  "Replace {} / {*} / {1}.. in TEMPLATE with the arguments, shell-quoted;
{raw} / {raw*} / {raw1} keep them verbatim. A brace after $ is the shell's."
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

(defun placeholder-value (key args)
  "The text {KEY} stands for: shell-quoted, unless KEY asks for the raw form."
  (multiple-value-bind (body raw) (raw-key key)
    (cond
      ((or (string= body "") (string= body "*"))
       (join-args (if raw args (mapcar #'sh-quote args))))
      ((every #'digit-char-p body) (quoted-value (positional-value body args) raw))
      (t (fail 'config-error
               "unknown placeholder {~a} (use {} {*} {1}..{n}, or {raw} {raw*} {raw1}..)" key)))))

(defun quoted-value (value raw)
  "VALUE as one shell word, or as itself when RAW."
  (if raw value (sh-quote value)))

(defun raw-key (key)
  "Values: the key without a leading raw, and whether it had one."
  (if (and (>= (length key) 3) (string= key "raw" :end1 3 :end2 3))
      (values (subseq key 3) t)
      (values key nil)))

(defun positional-value (key args)
  "The KEY-th argument, counting from one."
  (let ((number (parse-integer key)))
    (unless (<= 1 number (length args))
      (fail 'config-error "placeholder {~a} but only ~a argument~:p: ~a"
            key (length args) (join-args args)))
    (nth (1- number) args)))
