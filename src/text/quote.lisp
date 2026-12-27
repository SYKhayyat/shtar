(in-package :shtar.text)

(defun literal-namestring (string)
  "STRING, a file name as the user typed it, spelled as a Lisp namestring in which
* ? and [ are ordinary characters and not a wildcard."
  (namestring (sb-ext:parse-native-namestring string)))

(defun sh-quote (string)
  "A string that /bin/sh reads back as exactly STRING."
  (with-output-to-string (out)
    (princ #\' out)
    (loop for char across string
          do (if (char= char #\')
                 (princ "'\\''" out)
                 (princ char out)))
    (princ #\' out)))

(defun verb-name (name)
  "NAME as the symbol token a config reads back as its backend verb."
  (let ((up (string-upcase (string name))))
    (if (plain-token-p up)
        (string-downcase up)
        (bar-quote up))))

(defun plain-token-p (text)
  "Is TEXT an ordinary symbol token a config reads as the same symbol?"
  (and (plusp (length text))
       (not (string= text "."))
       (every (lambda (c) (or (alphanumericp c) (find c "-_.+*/"))) text)
       (not (number-token-p text))))

(defun number-token-p (text)
  "Would a Lisp reader take TEXT for a number, or refuse it as an unreadable token?"
  (let ((*read-eval* nil))
    (handler-case (numberp (read-from-string text))
      (error () t))))

(defun bar-quote (text)
  "TEXT between |...|, with each bar and backslash escaped inside."
  (with-output-to-string (out)
    (princ #\| out)
    (loop for c across text
          do (when (member c '(#\| #\\)) (princ #\\ out))
             (princ c out))
    (princ #\| out)))
