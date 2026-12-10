;;;; shape-test.lisp -- the rule the source lives by, checked mechanically.
;;;;
;;;; A file is one concept, and a definition is short enough to read at a
;;;; glance. The check reads src/ as text: a definition starts at a top-level
;;;; (defun ...), (defmacro ...) and so on, and its size is the number of
;;;; non-blank, non-comment lines until the form closes. Strings and comments
;;;; are skipped so a parenthesis inside a docstring cannot fool the count.
;;;;
;;;; DEFSTRUCT is not counted: a struct is a table of fields, not a decision, so
;;;; its length is its slot list and there is nothing to shorten.

(defparameter *source-directory* "src/")
(defparameter *max-file-lines* 100)
(defparameter *max-definition-lines* 10)
(defparameter *definition-heads*
  '("defun" "defmacro" "defmethod" "defgeneric" "define-condition"))
(defparameter *whitespace* '(#\Space #\Tab #\Return #\Newline))

(defvar *failures* 0)
(defvar *checked* 0)

(defun source-files ()
  (sort (directory (merge-pathnames "**/*.lisp" *source-directory*))
        #'string< :key #'namestring))

(defun read-lines (path)
  (with-open-file (in path :external-format :utf-8)
    (loop for line = (read-line in nil nil)
          while line collect line)))

(defun blank-p (line)
  (every (lambda (char) (member char *whitespace*)) line))

(defun comment-p (line)
  (let ((trimmed (string-left-trim *whitespace* line)))
    (and (plusp (length trimmed)) (char= (char trimmed 0) #\;))))

(defun counted-p (line)
  (and (not (blank-p line)) (not (comment-p line))))

(defun delimiter-p (char)
  (or (member char *whitespace*) (member char '(#\( #\)))))

(defun line-at (text index)
  (1+ (count #\Newline text :end (min index (length text)))))

(defun skip-string (text start)
  "The index just past the string that opens at START."
  (let ((index (1+ start)) (length (length text)))
    (loop while (< index length)
          for char = (char text index)
          do (cond ((char= char #\\) (incf index 2))
                   ((char= char #\") (return (1+ index)))
                   (t (incf index)))
          finally (return length))))

(defun definition-head (text start)
  "The first token after the opening parenthesis, lowercased."
  (let ((index (1+ start)))
    (loop while (and (< index (length text)) (delimiter-p (char text index)))
          do (incf index))
    (let ((begin index))
      (loop while (and (< index (length text))
                       (not (delimiter-p (char text index))))
            do (incf index))
      (string-downcase (subseq text begin index)))))

(defun scan-definitions (text)
  "List of (head start-line end-line) for each top-level definition form."
  (let ((length (length text))
        (index 0)
        (line 1)
        (depth 0)
        (start-line nil)
        (head nil)
        (found '()))
    (labels ((enter ()
               (setf start-line line head (definition-head text index)))
             (leave ()
               (push (list head start-line line) found)
               (setf start-line nil)))
      (loop while (< index length)
            for char = (char text index)
            do (cond
                 ((char= char #\;)
                  (setf index (or (position #\Newline text :start index) length)))
                 ((char= char #\")
                  (setf index (skip-string text index))
                  (setf line (line-at text index)))
                 ;; #\" is the character quote, not a string: skip the whole literal
                 ((and (char= char #\#) (< (+ index 2) length)
                       (char= (char text (1+ index)) #\\))
                  (incf index 3))
                 ((char= char #\()
                  (when (zerop depth) (enter))
                  (incf depth)
                  (incf index))
                 ((char= char #\))
                  (decf depth)
                  (incf index)
                  (when (and start-line (zerop depth)) (leave)))
                 (t (when (char= char #\Newline) (incf line))
                    (incf index)))))
    (nreverse found)))

(defun definition-lines (lines start end)
  "Non-blank, non-comment lines from START to END, counted as in the file."
  (let ((first (max 0 (1- start)))
        (last (min (1- (length lines)) (1- end))))
    (loop for number from first to last
          count (counted-p (nth number lines)))))

(defun check-file (path)
  (let* ((lines (read-lines path))
         (text (format nil "~{~a~%~}" lines))
         (name (namestring path)))
    (incf *checked*)
    (when (> (length lines) *max-file-lines*)
      (incf *failures*)
      (format t "FAIL ~a: ~a lines, limit ~a~%"
              name (length lines) *max-file-lines*))
    (dolist (definition (scan-definitions text))
      (destructuring-bind (head start end) definition
        (when (member head *definition-heads* :test #'string=)
          (let ((size (definition-lines lines start end)))
            (when (> size *max-definition-lines*)
              (incf *failures*)
              (format t "FAIL ~a:~a: ~a spans ~a code lines, limit ~a~%"
                      name start head size *max-definition-lines*))))))))

(dolist (path (source-files))
  (check-file path))

(format t "~%~a files checked, ~a over the shape~%" *checked* *failures*)
(sb-ext:exit :code (if (zerop *failures*) 0 1))
