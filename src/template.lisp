;;;; template.lisp -- placeholder expansion. Pure: no I/O, no globals, testable.

(in-package :shtar.template)

(defun home ()
  (or (sb-ext:posix-getenv "HOME") ""))

(defun arg-string (arg)
  "One argument as it will appear in a command.
A string is taken verbatim (a leading ~ means $HOME), a symbol loses its case,
a number is printed. Anything else is a mistake in the config."
  (typecase arg
    (string (home-expand arg))
    (symbol (string-downcase (symbol-name arg)))
    (integer (princ-to-string arg))
    (float (princ-to-string arg))
    (t (fail 'config-error "an argument must be a string, a symbol or a number, got ~s"
             arg))))

(defun home-expand (s)
  (cond ((string= s "~") (home))
        ((and (> (length s) 1) (char= (char s 0) #\~) (char= (char s 1) #\/))
         (concatenate 'string (home) (subseq s 1)))
        (t s)))

(defun join-args (args &optional (separator " "))
  (format nil (concatenate 'string "~{~a~^" separator "~}") args))

(defun placeholder-value (key args)
  (cond
    ((or (string= key "") (string= key "*")) (join-args args))
    ((every #'digit-char-p key)
     (let ((n (parse-integer key)))
       (unless (<= 1 n (length args))
         (fail 'config-error "placeholder {~a} but only ~a argument~:p: ~a"
               key (length args) (join-args args)))
       (nth (1- n) args)))
    (t (fail 'config-error "unknown placeholder {~a} (use {} {*} or {1}..{n})" key))))

(defun expand (template args)
  "Replace {} / {*} (all arguments, space separated) and {1}{2}... in TEMPLATE.
A brace after $ is the shell's -- ${HOME}, ${Version}, ${X:-default} -- and is
left alone, so a template can be real shell."
  (let* ((args (mapcar #'arg-string args))
         (n (length template)))
    (with-output-to-string (out)
      (loop with i = 0
            while (< i n)
            do (let ((c (char template i)))
                 (if (and (char= c #\{)
                          (not (and (plusp i) (char= (char template (1- i)) #\$)))
                          (position #\} template :start (1+ i)))
                     (let* ((close (position #\} template :start (1+ i)))
                            (key (subseq template (1+ i) close)))
                       (princ (placeholder-value key args) out)
                       (setf i (1+ close)))
                     (progn (princ c out) (incf i))))))))

(defun sh-quote (s)
  "A string that /bin/sh reads back as exactly S."
  (with-output-to-string (out)
    (princ #\' out)
    (loop for c across s
          do (if (char= c #\')
                 (princ "'\\''" out)
                 (princ c out)))
    (princ #\' out)))

(defun lines (text)
  "Non-empty trimmed lines of command output."
  (let ((out '()))
    (with-input-from-string (in text)
      (loop for line = (read-line in nil nil)
            while line
            for trimmed = (string-trim '(#\Space #\Tab #\Return) line)
            unless (zerop (length trimmed))
              do (push trimmed out)))
    (nreverse out)))

(defun json-string (text)
  "TEXT as a JSON string literal. Escapes what must be escaped and nothing else."
  (with-output-to-string (out)
    (princ #\" out)
    (loop for char across (princ-to-string text)
          do (case char
               (#\" (princ "\\\"" out))
               (#\\ (princ "\\\\" out))
               (#\Newline (princ "\\n" out))
               (#\Tab (princ "\\t" out))
               (t (princ char out))))
    (princ #\" out)))
