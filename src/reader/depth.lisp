;;;; How deep the reader would have to go, measured before it goes there.
;;;;
;;;; The Lisp reader recurses on the stack: twenty thousand nested parentheses
;;;; exhaust it and take the process with it. One pass counts parentheses outside
;;;; strings, comments and escapes, and the quote prefixes the reader also recurses
;;;; over, so the refusal is a config error instead of a crash.

(in-package :shtar.reader)

(defparameter *max-depth* 500
  "Deepest parenthesis nesting a config or a record may have.")

(defun too-deep-p (text)
  "Would TEXT make the reader recurse deeper than *max-depth*?"
  (> (text-depth text) *max-depth*))

(defun depth-two-char-p (text i a b)
  (and (< (1+ i) (length text))
       (char= (char text i) a)
       (char= (char text (1+ i)) b)))

(defun depth-quote-p (text i)
  (or (member (char text i) '(#\' #\` #\,) :test #'char=)
      (depth-two-char-p text i #\# #\')))

(defun depth-comment-start-p (text i)
  (or (char= (char text i) #\;)
      (depth-two-char-p text i #\# #\|)))

(defun depth-skip-block (text i)
  (let ((j (+ i 2)) (level 1) (n (length text)))
    (loop while (< j n)
          for a = (char text j)
          for b = (and (< (1+ j) n) (char text (1+ j)))
          do (cond ((and b (char= a #\#) (char= b #\|))
                    (incf level)
                    (incf j 2))
                   ((and b (char= a #\|) (char= b #\#))
                    (decf level)
                    (incf j 2)
                    (when (zerop level) (return j)))
                   (t (incf j)))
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

(defun text-depth (text)
  "The deepest reader recursion in TEXT, skipping strings, comments and escapes."
  (let ((depth 0) (top 0) (pending 0) (stack '()) (i 0) (n (length text)))
    (loop while (< i n)
          for c = (char text i)
          do (cond
               ((depth-two-char-p text i #\# #\\)
                (setf top (max top (+ depth pending)) pending 0 i (min (+ i 3) n)))
               ((depth-two-char-p text i #\# #\;)
                (incf pending)
                (setf top (max top (+ depth pending)) i (+ i 2)))
               ((depth-comment-start-p text i)
                (setf i (depth-skip-comment text i)))
               ((member c '(#\" #\|) :test #'char=)
                (setf top (max top (+ depth pending)) pending 0 i (depth-skip-delimited text i c)))
               ((member c '(#\Space #\Tab #\Newline #\Return #\Page) :test #'char=)
                (incf i))
               ((depth-quote-p text i)
                (incf pending)
                (setf top (max top (+ depth pending))
                      i (+ i (if (and (char= c #\#) (< (1+ i) n)) 2 1))))
               ((char= c #\()
                (push pending stack)
                (incf depth (1+ pending))
                (setf pending 0 top (max top depth) i (1+ i)))
               ((char= c #\))
                (when stack (decf depth (1+ (pop stack))))
                (setf depth (max 0 depth) pending 0 top (max top depth) i (1+ i)))
               (t
                (setf top (max top (+ depth pending)) pending 0 i (1+ i)))))
    top))
