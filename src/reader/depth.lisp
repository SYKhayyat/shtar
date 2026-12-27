;;;; How deep the reader would have to go, measured before it goes there.
;;;;
;;;; The Lisp reader recurses on the stack: twenty thousand nested parentheses
;;;; exhaust it and take the process with it. One pass counts parentheses outside
;;;; strings, comments and escapes, and the quote prefixes the reader also recurses
;;;; over, so the refusal is a config error instead of a crash.

(in-package :shtar.reader)

(defparameter *max-depth* 500
  "Deepest parenthesis nesting a config or a record may have.")

(defun depth-two-char-p (text i a b)
  (and (< (1+ i) (length text))
       (char= (char text i) a)
       (char= (char text (1+ i)) b)))

(defun depth-prefix-p (text i)
  "Does a quote prefix, a #\\ literal, or a reader dispatch prefix start at I?"
  (or (member (char text i) '(#\' #\` #\,) :test #'char=)
      (depth-two-char-p text i #\# #\')
      (depth-two-char-p text i #\# #\\)
      (depth-two-char-p text i #\# #\;)
      (depth-two-char-p text i #\# #\.)
      (depth-two-char-p text i #\# #\+)
      (depth-two-char-p text i #\# #\-)))

(defun depth-delimited-p (c)
  "Does C open a string or |symbol|, or is it blank space?"
  (or (member c '(#\" #\|) :test #'char=)
      (member c '(#\Space #\Tab #\Newline #\Return #\Page) :test #'char=)))

(defun depth-comment-start-p (text i)
  (or (char= (char text i) #\;)
      (depth-two-char-p text i #\# #\|)))

(defun depth-block-open-p (a b)
  "Do the two characters A and B open a nested #| block?"
  (and b (char= a #\#) (char= b #\|)))

(defun depth-block-close-p (a b)
  "Do the two characters A and B close the current #| block?"
  (and b (char= a #\|) (char= b #\#)))

(defun depth-block-advance (text j level)
  "One step into a #| block at J; return the new position and LEVEL."
  (let ((a (char text j))
        (b (and (< (1+ j) (length text)) (char text (1+ j)))))
    (cond ((depth-block-open-p a b) (values (+ j 2) (1+ level)))
          ((depth-block-close-p a b) (values (+ j 2) (1- level)))
          (t (values (1+ j) level)))))

(defun depth-skip-block (text i)
  "The index just past the #| block that opens at I, closed or not."
  (let ((j (+ i 2)) (level 1) (n (length text)))
    (loop while (< j n)
          do (multiple-value-setq (j level) (depth-block-advance text j level))
             (when (zerop level) (return j))
          finally (return j))))

(defun depth-skip-delimited (text i end)
  (let ((j (1+ i)) (n (length text)))
    (loop while (< j n)
          for char = (char text j)
          do (cond ((char= char #\\) (incf j 2))
                   ((char= char end) (return (1+ j)))
                   (t (incf j)))
          finally (return n))))

(defun depth-skip-comment (text i)
  (if (char= (char text i) #\;)
      (or (position #\Newline text :start i) (length text))
      (depth-skip-block text i)))
