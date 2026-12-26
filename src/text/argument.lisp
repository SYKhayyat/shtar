;;;; One config argument as the text a command carries.

(in-package :shtar.text)

(defun home ()
  (let ((home (sb-ext:posix-getenv "HOME")))
    (if (and home (plusp (length home))) home
        (let ((dir (user-homedir-pathname))) (if dir (namestring dir) "")))))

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

(defun home-fold-hit (out base hit)
  "Write ~/ for a home prefix at HIT and return the next search start."
  (write-string "~/" out)
  (+ hit (length base)))

(defun home-fold (arg)
  (let ((text (arg-string arg))
        (base (concatenate 'string (home) "/"))
        (out (make-string-output-stream)))
    (loop with at = 0
          for hit = (search base text :start2 at)
          do (write-string text out :start at :end (or hit (length text)))
             (if hit
                 (setf at (home-fold-hit out base hit))
                 (return (if (string= text (home)) "~" (get-output-stream-string out)))))))

(defun name-base (name)
  "NAME without its architecture qualifier, if it has one."
  (let ((colon (position #\: name)))
    (if colon (subseq name 0 colon) name)))

(defun arch-of (name)
  "The architecture qualifier of NAME, or NIL when NAME is bare."
  (let ((colon (position #\: name)))
    (and colon (subseq name (1+ colon)))))

(defparameter *arch-names*
  '((:x86-64 . "amd64") (:arm64 . "arm64") (:x86 . "i386") (:arm . "armhf")
    (:ppc64 . "ppc64el") (:riscv64 . "riscv64") (:s390x . "s390x"))
  "The Debian architecture name for each Lisp machine feature.")

(defun native-architecture ()
  "The architecture this machine's own packages carry, or NIL when unknown."
  (loop for (feature . name) in *arch-names*
        when (member feature *features*) return name))

(defun same-name-p (declared listed)
  "Does LISTED, an item the machine has, satisfy the declared name DECLARED?
A bare name covers any architecture; a qualified one only itself and this machine's own."
  (or (string= declared listed)
      (and (string= (name-base declared) (name-base listed))
           (or (null (arch-of declared))
               (and (null (arch-of listed))
                    (equal (arch-of declared) (native-architecture)))))))
