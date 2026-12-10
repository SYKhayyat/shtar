;;;; service -- a systemd unit that shall be running (and enabled).

(defbackend service
  :check  "systemctl is-active --quiet {1}"
  :apply  "sudo systemctl enable --now {1}"
  :revert "sudo systemctl disable --now {1}")
