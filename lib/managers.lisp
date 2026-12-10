;;;; managers -- one line for a package, whichever manager this machine has.
;;;;
;;;;   (include "managers")
;;;;   (pkg "ripgrep")              ; apt on Debian, dnf on Fedora: chosen here, once
;;;;   (pkg "ncdu" :via dnf)        ; this line, that manager, and nothing else
;;;;   (pkg "nodejs" :dnf "node")   ; under dnf the package is called node
;;;;   (setf *managers* '((dnf "dnf") (apt "apt-get")))   ; or reorder globally
;;;;
;;;; The choice is made while the file is read, from PATH, so every verb sees an
;;;; ordinary statement: check, sync, emit and the record learn nothing new. The
;;;; answer is per-machine because the record is per-config, and per-config
;;;; because a laptop and a server share a file, not a record.

(defparameter *managers*
  '((apt "apt-get") (dnf "dnf") (pacman "pacman")
    (zypper "zypper") (apk "apk") (brew "brew"))
  "Backend name and the program that proves the manager is here, in the order
they are tried. Set it in the config to change the order or the set.")

(defvar *chosen* nil)
(defvar *chosen-for* nil)

(defun manager-names () (mapcar #'car *managers*))

(defun manager-here-p (entry)
  (not (shtar.presence:missing (cadr entry))))

;; A probe is a process, so the answer is cached until *managers* changes.
(defun chosen-manager ()
  (unless (and *chosen* (eq *chosen-for* *managers*))
    (setf *chosen-for* *managers*
          *chosen* (or (car (find-if #'manager-here-p *managers*)) (caar *managers*))))
  *chosen*)

(defun manager-option (options)
  "The first KEY VALUE pair in OPTIONS whose KEY names a manager: (values key value)."
  (loop for (key value) on options by #'cddr
        when (and (keywordp key)
                  (member (symbol-name key) (manager-names) :test #'string-equal))
          return (values (symbol-name key) value)))

(defun manager-of (name options)
  "Values: the manager for THIS line, and the package name it knows it by."
  (let ((via (getf options :via)))
    (if via
        (values (string via) name)
        (multiple-value-bind (manager package) (manager-option options)
          (if manager (values manager package) (values (chosen-manager) name))))))

(defun declare-with (manager package)
  (let ((symbol (find-symbol (string-upcase manager) :shtar-user)))
    (unless (and symbol (fboundp symbol))
      (shtar.conditions:fail 'shtar.conditions:config-error
                             "~(~a~) is not a backend here, so (pkg ~s) cannot use it"
                             manager package))
    (funcall symbol package)))

(defun pkg (name &rest options)
  "Declare NAME with whichever manager is here. Options: :via MANAGER, or
MANAGER NAME as a pair, so a package called one thing under apt and another
under dnf is one line."
  (multiple-value-bind (manager package) (manager-of name options)
    (declare-with manager package)))
