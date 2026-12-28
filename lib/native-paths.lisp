;;;; native-paths -- dir, file and symlink with no process per statement.
;;;;
;;;; The shipped backends for these three run one command each. Include this
;;;; module to replace them with Lisp: the same statements, the same answers,
;;;; no shell. It is opt-in because the price is real and visible: a Lisp
;;;; backend has no shell form, so `emit sh' can no longer carry these three to
;;;; a machine without shtar.
;;;;
;;;;   (include "native-paths")

#-win32
(progn

(defun np-path (arg)
  "ARG as a literal Lisp namestring: * ? and [ are ordinary characters."
  (shtar.text:literal-namestring (arg-string arg)))

(defun np-directory-p (arg)
  "Is ARG an existing directory? `test -d', symlinks followed."
  (let ((probe (probe-file (np-path arg))))
    (and probe (null (pathname-name probe)))))

(defun np-directory-namestring (arg)
  "ARG ending in /, so ensure-directories-exist makes ARG itself."
  (let ((text (np-path arg)))
    (if (char= #\/ (char text (1- (length text))))
        text
        (concatenate 'string text "/"))))

(defun np-make-directory (arg)
  (handler-case (progn (ensure-directories-exist (np-directory-namestring arg)) t)
    (error () nil)))

(defun np-rmdir (arg)
  "`rmdir': only an empty directory goes; anything else is a failure."
  (handler-case (progn (sb-posix:rmdir (arg-string arg)) t)
    (error () nil)))

(defun np-same-bytes-p (left right)
  "`cmp -s': byte for byte; a missing file is not equal, and an unreadable one is an error."
  (let ((a (np-path left)) (b (np-path right)))
    (and (probe-file a) (probe-file b)
         (with-open-file (in-a a :element-type '(unsigned-byte 8))
           (with-open-file (in-b b :element-type '(unsigned-byte 8))
             (loop for x = (read-byte in-a nil :eof) for y = (read-byte in-b nil :eof)
                   always (eql x y) while (not (eq x :eof))))))))

(defun np-ensure-directory (arg)
  "Make the directory ARG lives in; a bare name has none."
  (let ((directory (directory-namestring (np-path arg))))
    (unless (string= directory "")
      (ensure-directories-exist directory))))

(defun np-write-bytes (from to)
  (with-open-file (in from :element-type '(unsigned-byte 8))
    (with-open-file (out to :direction :output :if-exists :supersede
                            :element-type '(unsigned-byte 8))
      (loop for byte = (read-byte in nil nil)
            while byte do (write-byte byte out)))))

(defun np-copy (source target)
  "`install -m 0644': the directory, the bytes, the mode."
  (handler-case
      (let ((to (arg-string target)))
        (np-ensure-directory target)
        (np-write-bytes (np-path source) (np-path target))
        (sb-posix:chmod to #o644)
        t)
    (error () nil)))

(defun np-present-p (path)
  "Is PATH there at all, a dangling symlink included?"
  (handler-case (progn (sb-posix:lstat path) t)
    (error () nil)))

(defun np-remove (arg)
  "`rm -f': gone, or never there, is success either way."
  (let ((path (arg-string arg)))
    (or (not (np-present-p path))
        (handler-case (progn (delete-file (np-path arg)) t)
          (error () nil)))))

(defun np-link-target (arg)
  "What ARG points at, or NIL when it is not a symlink."
  (handler-case (sb-posix:readlink (arg-string arg))
    (error () nil)))

(defun np-link-to-p (source link)
  (let ((target (np-link-target link)))
    (and target (string= target (arg-string source)))))

(defun np-link (source link)
  "`ln -sfn': replace the link, never follow it."
  (handler-case
      (let ((to (arg-string link)))
        (np-ensure-directory link)
        (ignore-errors (delete-file (np-path link)))
        (sb-posix:symlink (arg-string source) to)
        t)
    (error () nil)))

(defbackend dir
  :lisp (lambda (action args)
          (let ((path (cl:first args)))
            (ecase action
              (:check  (np-directory-p path))
              (:apply  (np-make-directory path))
              (:revert (np-rmdir path))))))

(defbackend file
  :lisp (lambda (action args)
          (let ((source (cl:first args)) (target (cl:second args)))
            (ecase action
              (:check  (np-same-bytes-p source target))
              (:apply  (np-copy source target))
              (:revert (np-remove target))))))

(defbackend symlink
  :lisp (lambda (action args)
          (let ((source (cl:first args)) (link (cl:second args)))
            (ecase action
              (:check  (np-link-to-p source link))
              (:apply  (np-link source link))
              (:revert (np-remove link))))))

)
