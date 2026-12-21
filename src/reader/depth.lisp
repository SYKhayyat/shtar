;;;; How deep the reader would have to go, measured before it goes there.
;;;;
;;;; The Lisp reader recurses on the stack, so a file of twenty thousand nested
;;;; parentheses exhausts it and takes the process with it. One pass counts
;;;; parentheses outside strings and comments, so the refusal is a config error
;;;; instead of a crash.

(in-package :shtar.reader)

(defparameter *max-depth* 500
  "Deepest parenthesis nesting a config or a record may have.")

(defun too-deep-p (text)
  "Does TEXT nest parentheses deeper than *max-depth*, outside strings/comments?"
  (> (text-depth text) *max-depth*))

(defun text-depth (text)
  "The deepest parenthesis nesting in TEXT, skipping strings and comments."
  (let ((depth 0) (top 0) (i 0))
    (loop while (< i (length text))
          do (multiple-value-setq (i depth) (depth-step text i depth))
             (setf top (max top depth)))
    top))

(defun depth-step (text i depth)
  "Values: where to read next and the depth after the lexeme at I."
  (let ((char (char text i)))
    (cond ((depth-comment-start-p text i) (values (depth-skip-comment text i) depth))
          ((char= char #\") (values (depth-skip-string text i) depth))
          ((depth-escaped-char-start-p text i) (values (min (+ i 3) (length text)) depth))
          ((char= char #\() (values (1+ i) (1+ depth)))
          ((char= char #\)) (values (1+ i) (max 0 (1- depth))))
          (t (values (1+ i) depth)))))

(defun depth-comment-start-p (text i)
  "Does a comment start at I: ; or #| ?"
  (let ((char (char text i)))
    (or (char= char #\;)
        (and (char= char #\#) (< (1+ i) (length text))
             (char= (char text (1+ i)) #\|)))))

(defun depth-skip-comment (text i)
  "The index just past the comment that starts at I."
  (if (char= (char text i) #\;)
      (or (position #\Newline text :start i) (length text))
      (let ((end (search "|#" text :start2 (+ i 2))))
        (if end (+ end 2) (length text)))))

(defun depth-escaped-char-start-p (text i)
  "Is #\\ at I the start of a character literal?"
  (and (char= (char text i) #\#) (< (1+ i) (length text))
       (char= (char text (1+ i)) #\\)))

(defun depth-skip-string (text i)
  "The index just past the string that opens at I."
  (let ((j (1+ i)) (n (length text)))
    (loop while (< j n)
          for char = (char text j)
          do (cond ((char= char #\\) (incf j 2))
                   ((char= char #\") (return (1+ j)))
                   (t (incf j)))
          finally (return n))))
