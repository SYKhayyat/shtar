;;;; One config argument as the text a command carries.

(in-package :shtar.text)

(defun home ()
  (or (sb-ext:posix-getenv "HOME") ""))

(defun home-expand (string)
  "STRING with a leading ~ replaced by the home directory."
  (cond ((string= string "~") (home))
        ((and (> (length string) 1)
              (char= (char string 0) #\~)
              (char= (char string 1) #\/))
         (concatenate 'string (home) (subseq string 1)))
        (t string)))

(defun arg-string (arg)
  "A string is taken verbatim (a leading ~ means $HOME), a symbol loses its
case, a number is printed. Anything else is a mistake in the config."
  (typecase arg
    (string (home-expand arg))
    (symbol (string-downcase (symbol-name arg)))
    ((or integer float) (princ-to-string arg))
    (t (fail 'config-error
             "an argument must be a string, a symbol or a number, got ~s" arg))))

(defun name-base (name)
  "NAME without its architecture qualifier, if it has one."
  (let ((colon (position #\: name)))
    (if colon (subseq name 0 colon) name)))

(defun same-name-p (a b)
  "Do A and B name the same item: equal, or one bare and one architecture-qualified?
Two different architectures are different names."
  (or (string= a b)
      (and (or (null (position #\: a)) (null (position #\: b)))
           (string= (name-base a) (name-base b)))))
