(in-package :shtar.reader)

(defun slurp (path)
  "The whole file. \"-\" means standard input, so an emitted config can be piped
back in: shtar emit sexp | shtar check --config -"
  (if (standard-input-p path)
      (slurp-standard-input)
      (slurp-file path)))

(defun standard-input-p (path)
  (and (stringp path) (string= path "-")))

(defun slurp-standard-input ()
  "Standard input as one string, decoded as UTF-8 whatever the stream's format."
  (let ((text (with-output-to-string (out)
                (loop for line = (read-line *standard-input* nil nil)
                      while line
                      do (write-line line out)))))
    (strip-bom
     (decode-utf8
      (sb-ext:string-to-octets text
                               :external-format (stream-external-format *standard-input*))))))

(defun slurp-file (path)
  "The whole file, read as a stream so a pipe or FIFO works too."
  (when (file-directory-p path)
    (fail 'config-error "cannot read ~a: it is a directory" path))
  (handler-case (text-of-file path)
    (error (condition)
      (fail 'config-error "cannot read ~a: ~a" path (shtar.text:brief condition)))))

(defun file-directory-p (path)
  "Is PATH an existing directory on disk?"
  (let ((found (ignore-errors (probe-file path))))
    (and found (null (pathname-name found)))))

(defun decode-utf8 (bytes)
  "BYTES as UTF-8 text; an invalid sequence is the caller's error to report."
  (sb-ext:octets-to-string bytes :external-format :utf-8))

(defun strip-bom (text)
  "TEXT without one leading UTF-8 byte-order mark."
  (if (and (plusp (length text)) (char= (char text 0) (code-char #xFEFF)))
      (subseq text 1)
      text))

#+win32
(defun text-of-file (path)
  "Every character of PATH, read as a stream on Windows."
  (with-open-file (in path :external-format :utf-8)
    (strip-bom (read-all in))))

#+win32
(defun read-all (in)
  "IN as one string, in chunks."
  (with-output-to-string (out)
    (let ((buffer (make-string 4096)))
      (loop for n = (read-sequence buffer in)
            while (plusp n)
            do (write-string buffer out :end n)))))

#-win32
(defun text-of-file (path)
  "Every character of PATH, read with read(2) until it says end of file.
SBCL's buffered reader asks select() before reading a FIFO, and macOS select()
does not call a named FIFO readable at end of file, so the refill would wait
there for ever; read(2) answers 0 at once and works on pipes and files alike."
  (with-open-file (in path :element-type '(unsigned-byte 8))
    (strip-bom (decode-utf8 (read-all-bytes (sb-sys:fd-stream-fd in))))))

#-win32
(defun read-all-bytes (fd)
  "Every byte read(2) gives from FD, in order, until it answers 0."
  (let ((buffer (make-array 4096 :element-type '(unsigned-byte 8)))
        (chunks '()))
    (loop for n = (read-chunk fd buffer)
          while (plusp n)
          do (push (subseq buffer 0 n) chunks))
    (apply #'concatenate '(vector (unsigned-byte 8)) (nreverse chunks))))

#-win32
(defun read-chunk (fd buffer)
  "One read(2) into BUFFER: the count, 0 at end of file, retrying EINTR."
  (sb-sys:with-pinned-objects (buffer)
    (loop for (count . errno) = (chunk-read fd (sb-sys:vector-sap buffer)
                                            (length buffer))
          when count return count
          unless (eql errno sb-unix:eintr)
            do (error "read(2) failed: errno ~a" errno))))

#-win32
(defun chunk-read (fd sap length)
  "One read(2) of LENGTH bytes at SAP: (count . errno); count NIL on error."
  (multiple-value-bind (count errno) (sb-unix:unix-read fd sap length)
    (cons count errno)))
