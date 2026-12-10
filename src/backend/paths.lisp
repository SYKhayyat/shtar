;;;; Directories as the tool reads them from the command line.

(in-package :shtar.backend)

(defun as-directory (thing)
  "THING as a directory pathname, whether it was written with a trailing slash
or not."
  (let ((path (pathname thing)))
    (if (or (null (pathname-name path)) (equal (pathname-name path) ""))
        path
        (make-pathname :defaults path :name nil :type nil :version nil
                       :directory (append (or (pathname-directory path)
                                              '(:relative))
                                          (list (pathname-name path)))))))

(defun split-path (thing)
  "A directory, or a colon separated list of them, as a list."
  (if (listp thing)
      thing
      (loop with text = (princ-to-string thing)
            with start = 0
            for colon = (position #\: text :start start)
            collect (subseq text start colon)
            while colon
            do (setf start (1+ colon)))))
