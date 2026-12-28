;;;; Reading backends off a search path.

(in-package :shtar.backend)

(defun as-directory (thing)
  "THING as a directory pathname, trailing slash or not; backends.d is one name."
  (let ((path (pathname thing)))
    (if (or (null (pathname-name path)) (equal (pathname-name path) ""))
        path
        (make-pathname :defaults path :name nil :type nil :version nil
                       :directory (append (or (pathname-directory path)
                                              '(:relative))
                                          (list (directory-component path)))))))

(defun directory-component (path)
  "PATH's final component as written, name and type together."
  (let ((name (pathname-name path))
        (type (pathname-type path)))
    (if type (concatenate 'string name "." type) name)))

(defparameter *path-separator* #+win32 #\; #-win32 #\:
  "What separates directories in a search path. A semicolon on Windows: a
colon there belongs to the drive letter, C:/... .")

(defun split-path (thing)
  "A directory, or a search-path list of them, as a list."
  (if (listp thing)
      thing
      (loop with text = (princ-to-string thing)
            with start = 0
            for next = (position *path-separator* text :start start)
            collect (subseq text start next)
            while next
            do (setf start (1+ next)))))

(defun backend-origin-directory (name)
  "The directory of the file that defined backend NAME, or NIL."
  (let ((origin (gethash (string-downcase (string name)) *backend-origin*)))
    (when origin
      (let ((path (pathname origin)))
        (string-right-trim "/"
          (namestring (merge-pathnames
                       (make-pathname :defaults path :name nil :type nil :version nil))))))))

(defun join-path (directories)
  "DIRECTORIES joined with the platform's path separator."
  (with-output-to-string (out)
    (loop for (directory . rest) on directories
          do (princ directory out)
             (when rest (princ *path-separator* out)))))

(defun load-backends (directories)
  "Read every backends/*.lisp along DIRECTORIES, in order.

Later directories win, which is the Emacs load-path rule and what makes a
user's own backends shadow the shipped ones."
  (let ((dirs (split-path directories)))
    (setf *backend-dir* (join-path dirs))
    (clrhash *backends*)
    (clrhash *backend-origin*)
    (mapc #'load-backend-directory dirs)))

;; Not checked here: a config may define its own backends with DEFBACKEND, so
;; "none loaded" is only an error once the config file has been read.

(defun load-backend-directory (dir)
  (dolist (file (directory-files dir))
    (shtar.reader:read-and-eval-file file)))

(defun directory-files (dir)
  (sort (cl:directory (merge-pathnames "*.lisp" (as-directory dir)))
        #'string< :key #'princ-to-string))

(defun check-backends-found ()
  (when (zerop (hash-table-count *backends*))
    (fail 'backend-error
          "no backends in ~a -- a config can say nothing without one"
          *backend-dir*))
  (check-after-targets)
  (backend-names))
