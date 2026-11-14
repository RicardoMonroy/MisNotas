#!/usr/bin/env bash
# Instala MisNotas para el usuario actual: binario en ~/.local/share/misnotas
# y lanzador en el menú de aplicaciones.
# - Dentro del paquete descargado (bundle/ junto a este script): usa ese binario.
# - Dentro del repositorio: compila primero en modo release.
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"

if [[ -x "$here/bundle/misnotas" ]]; then
  bundle="$here/bundle"
  icon="$here/icon.png"
else
  cd "$here/.."
  flutter build linux --release
  bundle="$PWD/build/linux/x64/release/bundle"
  icon="$PWD/assets/icon/icon.png"
fi

dest="$HOME/.local/share/misnotas"
rm -rf "$dest"
mkdir -p "$dest"
cp -r "$bundle/." "$dest/"
cp "$icon" "$dest/icon.png"

apps="$HOME/.local/share/applications"
mkdir -p "$apps"
cat > "$apps/dev.misnotas.misnotas.desktop" <<DESKTOP
[Desktop Entry]
Type=Application
Name=MisNotas
Comment=Notas a mano, PDFs y clases de matemáticas
Exec=$dest/misnotas %f
Icon=$dest/icon.png
Terminal=false
Categories=Office;Education;Graphics;
StartupWMClass=dev.misnotas.misnotas
DESKTOP

update-desktop-database "$apps" 2>/dev/null || true
echo "MisNotas instalado en $dest"
