(in-package :shtar.report)

(defparameter *tags*
  '((:ok . "[ ok ]") (:missing . "[ -- ]") (:changed . "[chg ]")
    (:pruned . "[rm  ]") (:drift . "[drift]") (:unknown . "[ ? ]")
    (:failed . "[FAIL]") (:skipped . "[skip]")
    (:orphan . "[orph]") (:forgotten . "[forg]"))
  "Fixed-width on purpose: a tag that changes width makes two runs hard to diff.")

(defun tag (state)
  (or (cdr (assoc state *tags*)) "[?????]"))
