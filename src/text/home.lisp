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
