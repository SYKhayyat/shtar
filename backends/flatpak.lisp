;;;; flatpak -- desktop apps from flathub. (flatpak "org.mozilla.firefox")
(defbackend flatpak
  :check  "flatpak info -- {1} >/dev/null 2>&1"
  :apply  "flatpak install -y --noninteractive -- flathub {1}"
  :revert "flatpak uninstall -y --noninteractive -- {1}"
  :list   "flatpak list --app --columns=application"
  :list-complete t)
