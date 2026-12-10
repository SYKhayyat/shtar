;;;; gsettings -- a desktop setting. (gsettings SCHEMA KEY VALUE), the value as
;;;; gsettings prints it: (gsettings "org.gnome.desktop.interface" "color-scheme" "'prefer-dark'")
(defbackend gsettings
  :check  "test \"$(gsettings get '{1}' '{2}')\" = \"{3}\""
  :apply  "gsettings set '{1}' '{2}' \"{3}\""
  :revert "gsettings reset '{1}' '{2}'")
