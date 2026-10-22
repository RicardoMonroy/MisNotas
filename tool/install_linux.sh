#!/usr/bin/env bash
# Compila MisNotas en release y lo instala para el usuario actual:
# binario en ~/.local/share/misnotas y lanzador en el menú de aplicaciones.
set -euo pipefail
cd "$(dirname "$0")/.."

flutter build linux --release

dest="$HOME/.local/share/misnotas"
rm -rf "$dest"
mkdir -p "$dest"
cp -r build/linux/x64/release/bundle/. "$dest/"
cp assets/icon/icon.png "$dest/icon.png"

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
