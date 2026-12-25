(in-package :shtar.presence)

(defparameter *borrowed*
  '("sudo" "doas" "env" "exec" "command" "nice" "ionice" "time" "nohup")
  "Words that come before the program instead of being it.")

(defun missing (command)
  "The program COMMAND starts with, when this machine does not have it, else NIL."
  (when command
    (let ((program (program-of command)))
      (when (and program (not (on-path-p program))) program))))

(defun on-path-p (program)
  (zerop (nth-value 1 (run-sh (format nil "command -v ~a" (sh-quote program))))))

(defun program-of (command)
  "The program COMMAND starts with, or NIL when that is not something to guess at.
VAR=value is an environment and not a program; a word with shell syntax in it --
a quote, a redirect, a subshell -- means the shape is not one this can read, and
guessing would skip a statement that was only badly quoted."
  (loop for word in (words command)
        for inner = (assigned-program word)
        when inner return inner
        unless (skippable-word-p word)
          return (and (plain-word-p word) word)))

(defun assigned-program (word)
  "The program in the command substitution of NAME=$(PROGRAM ..., or NIL."
  (let ((at (search "$(" word)))
    (when at
      (let ((program (subseq word (+ at 2))))
        (and (plusp (length program)) (plain-word-p program) program)))))

(defun skippable-word-p (word)
  "An environment assignment, or a word that stands before the program."
  (or (member word *borrowed* :test #'string=)
      (assignment-p word)))

(defun assignment-p (word)
  (let ((equals (position #\= word)))
    (and equals (plusp equals) (not (find #\/ (subseq word 0 equals))))))

(defun plain-word-p (word)
  "Is WORD the shape of a program name, with no shell syntax to guess at?"
  (and (plusp (length word))
       (loop for char across word
             always (or (alphanumericp char) (find char "-_./+")))))

(defun words (text)
  (let ((out '()) (start 0) (end (length text)))
    (loop for index from 0 to end
          for char = (and (< index end) (char text index))
          when (or (null char) (member char '(#\Space #\Tab #\Newline)))
            do (when (> index start) (push (subseq text start index) out))
               (setf start (1+ index)))
    (nreverse out)))
