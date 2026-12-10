;;;; The command line: arguments, paths, exit codes, commands by name.

(in-package :cl-user)

(defpackage :shtar.cli
  (:use :cl :shtar.conditions :shtar.statement :shtar.backend
        :shtar.reader :shtar.engine :shtar.render :shtar.report)
  (:import-from :shtar.record #:*record-path* #:*record-key*)
  (:export #:main #:main-entry #:arguments))
