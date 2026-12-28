;;;; One pass over text, stepping a cursor and counting how deep the reader goes.
;;;;
;;;; The skip helpers live in depth.lisp; this file is the state they move.

(in-package :shtar.reader)

(defstruct (depth-state (:conc-name ds-))
  "The cursor and running counts of one text-depth pass."
  (i 0) (depth 0) (top 0) (pending 0) (guard 0) (stack '()) (frames '()) (atom nil))

(defun ds-raise (s)
  "Record the depth of S with its pending quote prefixes counted in."
  (setf (ds-top s) (max (ds-top s) (+ (ds-depth s) (ds-pending s) (ds-guard s)))))

(defun ds-note (s)
  "Record the depth of S with pending prefixes, then clear the pending count."
  (ds-raise s)
  (setf (ds-pending s) 0))

(defun ds-finish-datum (s)
  "Settle the reader-conditionals whose guarded datum just ended."
  (loop while (ds-frames s)
        for frame = (car (ds-frames s))
        do (cond ((eq frame :feature) (setf (car (ds-frames s)) :guarded) (return))
                 ((eq frame :discard) (pop (ds-frames s)) (return))
                 ((eq frame :guarded)
                  (pop (ds-frames s)) (decf (ds-guard s)))
                 (t (return)))))

(defun ds-end-atom (s)
  "Finish the ordinary atom being read, if any, as one complete datum."
  (when (ds-atom s)
    (setf (ds-atom s) nil) (ds-finish-datum s)))

(defun ds-close-frames (s)
  "Forget the conditionals opened inside a list that just closed."
  (loop while (ds-frames s)
        for frame = (pop (ds-frames s))
        do (cond ((eq frame :list) (return))
                 ((not (eq frame :discard)) (decf (ds-guard s))))))

(defun depth-push-guard (s i)
  "Count a #+/#- conditional prefix, which guards the datum that follows."
  (incf (ds-guard s)) (push :feature (ds-frames s)) (ds-raise s)
  (setf (ds-i s) (+ i 2)))

(defun depth-step-prefix (s text i c n)
  "Skip a #\\ literal, or count a #; or quote prefix at I as pending depth."
  (cond ((depth-two-char-p text i #\# #\\) (ds-note s) (setf (ds-i s) (min (+ i 3) n))
         (ds-finish-datum s))
        ((depth-two-char-p text i #\# #\;) (incf (ds-pending s)) (ds-raise s)
         (push :discard (ds-frames s)) (setf (ds-i s) (+ i 2)))
        ((or (depth-two-char-p text i #\# #\+) (depth-two-char-p text i #\# #\-))
         (depth-push-guard s i))
        (t (incf (ds-pending s)) (ds-raise s)
           (setf (ds-i s) (+ i (if (and (char= c #\#) (< (1+ i) n)) 2 1))))))

(defun depth-step-delimited (s text i c)
  "Skip the string or |symbol| that C opens at I, or one blank character."
  (if (member c '(#\" #\|) :test #'char=)
      (progn (ds-note s) (setf (ds-i s) (depth-skip-delimited text i c))
             (ds-finish-datum s))
      (incf (ds-i s))))

(defun depth-open-paren (s i)
  "Record an opening parenthesis at I: its pending quotes join the depth."
  (push (ds-pending s) (ds-stack s))
  (push :list (ds-frames s))
  (incf (ds-depth s) (1+ (ds-pending s)))
  (setf (ds-pending s) 0 (ds-top s) (max (ds-top s) (ds-depth s)) (ds-i s) (1+ i)))

(defun depth-close-paren (s i)
  "Close a parenthesis at I, giving back the quotes its opener carried."
  (when (ds-stack s) (decf (ds-depth s) (1+ (pop (ds-stack s)))))
  (ds-close-frames s)
  (setf (ds-depth s) (max 0 (ds-depth s)) (ds-pending s) 0
        (ds-top s) (max (ds-top s) (ds-depth s)) (ds-i s) (1+ i))
  (ds-finish-datum s))

(defun depth-step (s text)
  "Advance the depth state S over the character of TEXT at its cursor."
  (let ((i (ds-i s)) (c (char text (ds-i s))) (n (length text)))
    (cond ((depth-prefix-p text i) (ds-end-atom s) (depth-step-prefix s text i c n))
          ((depth-comment-start-p text i) (ds-end-atom s)
           (setf (ds-i s) (depth-skip-comment text i)))
          ((depth-delimited-p c) (ds-end-atom s) (depth-step-delimited s text i c))
          ((char= c #\() (ds-end-atom s) (depth-open-paren s i))
          ((char= c #\)) (ds-end-atom s) (depth-close-paren s i))
          (t (setf (ds-atom s) t) (ds-note s) (incf (ds-i s))))))

(defun text-depth (text)
  "The deepest reader recursion in TEXT, skipping strings, comments and escapes."
  (let ((s (make-depth-state)) (n (length text)))
    (loop while (< (ds-i s) n) do (depth-step s text))
    (ds-end-atom s)
    (ds-top s)))

(defun too-deep-p (text)
  "Would TEXT make the reader recurse deeper than *max-depth*?"
  (> (text-depth text) *max-depth*))
