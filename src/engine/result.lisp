(in-package :shtar.engine)

(defstruct (result (:constructor make-result (stmt state detail &optional lock)))
  (stmt nil :read-only t)
  (state :ok)
  (detail nil)
  (lock nil))                  ; what the backend's :lock said, when it has one
