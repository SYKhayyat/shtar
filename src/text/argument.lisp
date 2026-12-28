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
case and expands ~ the same way, a number is printed. Anything else is a
mistake in the config."
  (typecase arg
    (string (home-expand arg))
    (symbol (home-expand (string-downcase (symbol-name arg))))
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

(defparameter *rpm-arch-names*
  '("x86_64" "noarch" "i686" "i586" "i386" "i486" "aarch64" "armv7hl" "armv7hnl"
    "armv6hl" "armhfp" "ppc64" "ppc64le" "s390x" "riscv64" "src")
  "The dnf architectures a name.arch item may end with.")

(defun dot-arch (name)
  "The index of the dot before a dnf architecture suffix of NAME, or NIL."
  (let ((dot (position #\. name :from-end t)))
    (and dot (member (subseq name (1+ dot)) *rpm-arch-names* :test #'string=) dot)))

(defun name-base (name)
  "NAME without its architecture qualifier, if it has one."
  (let ((cut (or (position #\: name) (dot-arch name))))
    (if cut (subseq name 0 cut) name)))

(defun arch-of (name)
  "The architecture qualifier of NAME, or NIL when NAME is bare."
  (let ((cut (or (position #\: name) (dot-arch name))))
    (and cut (subseq name (1+ cut)))))

(defparameter *arch-names*
  '((:x86-64 "amd64" "x86_64") (:arm64 "arm64" "aarch64") (:x86 "i386" "i686")
    (:arm "armhf" "armv7hl") (:ppc64 "ppc64el" "ppc64le")
    (:riscv64 "riscv64" "riscv64") (:s390x "s390x" "s390x"))
  "The Debian and dnf architecture names for each Lisp machine feature.")

(defun native-architecture ()
  "The architecture this machine's own packages carry, or NIL when unknown."
  (second (assoc-if (lambda (feature) (member feature *features*)) *arch-names*)))

(defun native-rpm-architecture ()
  "The dnf architecture name this machine's own packages carry, or NIL."
  (third (assoc-if (lambda (feature) (member feature *features*)) *arch-names*)))

(defun native-arch-p (arch)
  "Is ARCH this machine's own, or the architecture noarch?"
  (or (string= arch "noarch")
      (equal arch (native-architecture))
      (equal arch (native-rpm-architecture))))

(defun same-name-p (declared listed)
  "Does LISTED, an item the machine has, satisfy the declared name DECLARED?
A bare name covers any architecture; a qualified one only itself and this machine's own."
  (or (string= declared listed)
      (and (string= (name-base declared) (name-base listed))
           (or (null (arch-of declared))
               (and (null (arch-of listed))
                    (native-arch-p (arch-of declared)))))))
