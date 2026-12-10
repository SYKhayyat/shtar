;;;; report.lisp -- results in, lines out.

(in-package :shtar.report)

(defparameter *tags*
  '((:ok . "[ ok ]") (:missing . "[ -- ]") (:changed . "[chg ]")
    (:pruned . "[rm  ]") (:drift . "[drift]") (:unknown . "[ ? ]")
    (:failed . "[FAIL]") (:skipped . "[skip]"))
  "Deliberately plain and fixed-width: the output is read by an eye, and a tag
that changes width between runs makes a diff of two runs unreadable.")

(defun tag (state)
  (or (cdr (assoc state *tags*)) "[?????]"))

(defun print-results (results &key (stream *standard-output*))
  (let ((width (max 6 (loop for result in results
                            maximize (length (stmt-backend (result-stmt result)))))))
    (dolist (result results)
      (let* ((statement (result-stmt result))
             (args (join-args (mapcar #'arg-string (stmt-args statement))))
             (state (result-state result)))
        (format stream "~a ~va  ~a~%" (tag state) width (stmt-backend statement) args)
        (when (and (result-detail result)
                   (member state '(:changed :pruned :failed :drift :skipped)))
          (format stream "       ~a~%" (result-detail result))))))
  (values))

(defun count-state (results state)
  (count state results :key #'result-state))

(defun failed-count (results)
  (count-state results :failed))

(defun unsatisfied (results)
  "States that mean the machine does not match the file."
  (member-results results '(:missing :failed :drift)))

(defun member-results (results states)
  (remove-if-not (lambda (r) (member (result-state r) states)) results))

;;; --- reporters: the shape of what check and sync say ----------------------
;;;
;;; `emit` answers "what would run" and is a registry. This answers "what
;;; happened" and was a hardcoded shape -- the same asymmetry, one layer down.

(defvar *reporters* (make-hash-table :test 'equal)
  "Format name -> function of (results stream).")

(defun register-reporter (name function)
  (setf (gethash (string-downcase (string name)) *reporters*) function)
  (string-downcase (string name)))

(defmacro defreporter (name (results stream) &body body)
  "Define how check and sync report, in the config file.

  (defreporter tally (results stream)
    (format stream \"~a ok, ~a missing~%\"
            (count :ok results :key #'result-state)
            (count :missing results :key #'result-state)))

Available in the body: RESULT-BACKEND, RESULT-ARGS, RESULT-STATE,
RESULT-DETAIL, RESULT-INVERTED."
  `(register-reporter ,(string name) (lambda (,results ,stream) ,@body)))

(defun reporter-names ()
  (sort (loop for key being the hash-keys of *reporters* collect key) #'string<))

(defun reporter (format-name)
  (or (gethash (string-downcase (string format-name)) *reporters*)
      (fail 'config-error "no report format ~s. There is: ~{~a~^, ~}. A config file can add one with DEFREPORTER."
            format-name (reporter-names))))

(defun report (results format-name &optional (stream *standard-output*))
  (funcall (reporter format-name) results stream))

;;; The vocabulary a reporter body is given.
(defun result-backend (result) (stmt-backend (result-stmt result)))
(defun result-args (result) (stmt-args (result-stmt result)))
(defun result-inverted (result) (stmt-inverted (result-stmt result)))

(defun summary-line (results &key (stream *standard-output*))
  (let ((parts (loop for (label . state)
                       in '(("ok" . :ok) ("missing" . :missing) ("changed" . :changed)
                            ("removed" . :pruned) ("drift" . :drift)
                            ("unknown" . :unknown) ("failed" . :failed))
                     for n = (count-state results state)
                     when (plusp n)
                       collect (format nil "~a ~a" n label))))
    (format stream "~%~a statement~:p: ~a~%"
            (length results)
            (if parts (format nil "~{~a~^, ~}" parts) "nothing to do")))
  (values))

(register-reporter
 "human"
 (lambda (results stream)
   (print-results results :stream stream)
   (summary-line results :stream stream)))

(register-reporter
 "json"
 (lambda (results stream)
   (format stream "{\"results\":[~%")
   (loop for result in results
         for first = t then nil
         do (progn
              (unless first (format stream ",~%"))
              (format stream "  {\"backend\":~a,\"args\":[~{~a~^,~}],\"absent\":~a,\"state\":\"~(~a~)\"~@[,\"detail\":~a~]}"
                      (json-string (result-backend result))
                      (mapcar #'json-string
                              (mapcar #'arg-string (result-args result)))
                      (if (result-inverted result) "true" "false")
                      (or (result-state result) :ok)
                      (let ((detail (result-detail result)))
                        (when detail (json-string detail))))))
   (format stream "~%],\"counts\":{~{~a~^,~}}}~%"
           (loop for state in '(:ok :missing :changed :pruned :drift :unknown :failed)
                 for n = (count state results :key #'result-state)
                 when (plusp n)
                   collect (format nil "\"~(~a~)\":~a" state n)))))

;;; The config language gets these names.
(eval-when (:load-toplevel :execute)
  (let ((package (find-package :shtar-user)))
    (dolist (symbol '(defreporter result-backend result-args result-state
                      result-detail result-inverted))
      (import symbol package))))
