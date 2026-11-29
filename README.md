# MisNotas

Cuaderno digital para escribir a mano: minimalista por fuera y potente por dentro. Está pensado para un profesor de matemáticas que toma notas con lápiz óptico, da clase compartiendo pantalla y anota o firma PDFs.

- **Plataformas:** Android (tabletas con lápiz), Linux, Windows y macOS.
- **Gratis y de código abierto** ([MIT](LICENSE)). No necesita cuenta.
- **Tus archivos son tuyos:** cada cuaderno es un archivo en una carpeta que tú eliges, y puedes sincronizarla con Google Drive o cualquier otro servicio.

[**⬇ Descargar la última versión**](https://github.com/RicardoMonroy/MisNotas/releases/latest)

![Editor: clase de función cuadrática con fórmulas LaTeX, figuras, resaltador y nota adhesiva](docs/screenshots/editor.png)

---

## Funciones

### Escritura
- Tinta sensible a la presión, con pluma y resaltador; 6 colores y 3 grosores. La app recuerda el color y el grosor que usaste por última vez.
- **Palm rejection:** el lápiz dibuja y el dedo desplaza o hace zoom. Si quieres, puedes activar "Dibujar con el dedo".
- **Borrador:** borra el trazo que tocas o la página completa (con Deshacer). El botón lateral del lápiz y la punta trasera también borran.
- **Lazo:** selecciona trazos y objetos para moverlos, escalarlos, cambiarles el color, copiarlos o borrarlos.
- **Mover (✋):** arrastrar sobre un objeto lo mueve; arrastrar en vacío desplaza el lienzo.
- Deshacer y rehacer.

### Páginas y papel

![Biblioteca con carpetas y miniaturas de cuadernos](docs/screenshots/biblioteca.png)

- Cuadernos con páginas (A4, Carta, A5 o Pizarra 16:9, en vertical u horizontal) o **lienzo infinito**.
- 9 papeles: blanco, rayado, cuadrícula de 5 mm, cuadrícula de 1 cm, puntos, milimétrico, plano cartesiano, isométrico y pentagrama.
- Fondo claro u oscuro (pizarra) y márgenes configurables.

### Matemáticas y clase

![Pizarra oscura con un triángulo, fórmulas y el transportador](docs/screenshots/pizarra.png)

- **Figuras editables:** línea, flecha, rectángulo, elipse, círculo, triángulo y ejes con marcas.
- **Reconocimiento de figuras:** si dibujas un círculo, un triángulo o una línea y mantienes el lápiz quieto un momento, se convierte en una figura limpia.
- **Texto con fórmulas LaTeX:** escribe `$\frac{b \cdot h}{2}$` dentro del texto y se compone como fórmula.
- **Instrumentos:** regla, escuadra y transportador. Puedes moverlos y girarlos, y el trazo que empiezas junto a un borde se ajusta a él.
- **Presentación:** puntero láser, tinta temporal que se desvanece sola y modo presentación (`F5`) con una barra mínima. Está pensado para compartir pantalla en Teams o Zoom.
- Stickers (emoji y símbolos matemáticos) e imágenes.

### PDF
- Importar un PDF como cuaderno y escribir, resaltar o añadir notas adhesivas encima.
- Insertar páginas en blanco entre las páginas del PDF.
- **Firmas:** guarda tus firmas y colócalas en cualquier documento.
- Exportar a PDF o a PNG.

### Tableta gráfica en Linux (Hyprland)
Desde el menú ⋮ → *Tableta gráfica*, el área de la tableta (por ejemplo, una UGEE S640) se puede ajustar a **la ventana** o a **la página visible**. Así toda el área de la tableta cae sobre el documento y no sobre todo el monitor. El mapeo original se restaura al cerrar la app.

---

## Instalación

Descarga el archivo de tu sistema desde [Releases](https://github.com/RicardoMonroy/MisNotas/releases/latest).

> Las versiones no están firmadas con un certificado comercial. Por eso Windows, macOS y Android muestran avisos de seguridad la primera vez. Abajo se explica cómo continuar en cada caso.

### Android (tabletas y teléfonos, Android 7.0 o superior)
1. Descarga `MisNotas-android.apk` en la tableta.
2. Ábrelo. Si Android lo pide, permite *Instalar apps desconocidas* para tu navegador o gestor de archivos.
3. Toca **Instalar**.

Para actualizar, instala el APK nuevo encima; tus cuadernos se conservan.

### Windows 10/11 (64 bits)
1. Descarga `MisNotas-windows-x64.zip` y descomprímelo, por ejemplo en `C:\Users\<tú>\Apps\MisNotas`.
2. Ejecuta `misnotas.exe`.
3. Si aparece *Windows protegió su PC*, haz clic en **Más información → Ejecutar de todas formas**.
4. Opcional: clic derecho en `misnotas.exe` → *Mostrar más opciones → Enviar a → Escritorio (crear acceso directo)*.

Si la app no abre y aparece un error de `MSVCP140.dll` o `VCRUNTIME140.dll`, instala el [Visual C++ Redistributable](https://aka.ms/vs/17/release/vc_redist.x64.exe).

### macOS 11 o superior (Intel y Apple Silicon)
1. Descarga `MisNotas-macos.zip` y descomprímelo.
2. Arrastra `MisNotas.app` a **Aplicaciones**.
3. La primera vez, haz **clic derecho → Abrir → Abrir**. Como la app no está firmada, un doble clic normal la bloquea.

   Si macOS dice que la app "está dañada", ejecuta esto en la Terminal y vuelve a abrirla:
   ```bash
   xattr -dr com.apple.quarantine /Applications/MisNotas.app
   ```

### Linux (x86-64)
1. Descarga `MisNotas-linux-x64.tar.gz`.
2. Descomprímelo e instálalo:
   ```bash
   tar -xzf MisNotas-linux-x64.tar.gz
   ./MisNotas/install.sh
   ```
3. Busca **MisNotas** en el menú de aplicaciones.

El instalador copia la app a `~/.local/share/misnotas` y crea el lanzador en `~/.local/share/applications`. No necesita `sudo`. Requiere GTK 3, que ya viene en casi todas las distribuciones de escritorio.

Para desinstalar:
```bash
rm -rf ~/.local/share/misnotas ~/.local/share/applications/dev.misnotas.misnotas.desktop
```

---

## Sincronizar con Google Drive

La biblioteca es una carpeta normal: las subcarpetas son carpetas y cada cuaderno es un archivo `.misnota`. Para sincronizarla:

1. En MisNotas, abre ⚙ **Ajustes → Cambiar carpeta** y elige una carpeta sincronizada.
2. Sincroniza esa carpeta con la herramienta de tu sistema:

| Sistema | Herramienta |
|---|---|
| Windows / macOS | [Google Drive para escritorio](https://www.google.com/drive/download/) |
| Linux | [rclone](https://rclone.org/drive/) (`rclone bisync`) |
| Android | Una app de sincronización de carpetas, por ejemplo FolderSync o Autosync for Google Drive |

En Android, la app pide el permiso *Acceso a todos los archivos* para poder usar una carpeta compartida.

Ejemplo con rclone en Linux (después de configurar un remoto `gdrive` con `rclone config`). Ejecuta primero la sincronización inicial:
```bash
rclone bisync ~/MisNotas gdrive:MisNotas --resync
```
Después, cada vez que quieras sincronizar:
```bash
rclone bisync ~/MisNotas gdrive:MisNotas
```

> Evita editar el mismo cuaderno en dos dispositivos a la vez antes de sincronizar: gana la última copia.

---

## Atajos de teclado (escritorio)

| Atajo | Acción |
|---|---|
| `P` / `H` / `E` | Pluma / resaltador / borrador |
| `V` | Mover |
| `L` | Lazo |
| `F` | Figuras |
| `T` | Texto y fórmulas |
| `K` / `G` | Puntero láser / tinta temporal |
| `R` | Mostrar u ocultar la regla |
| `F5` | Modo presentación |
| `Ctrl+Z` | Deshacer |
| `Ctrl+Shift+Z` o `Ctrl+Y` | Rehacer |
| `Ctrl+C` / `Ctrl+V` | Copiar / pegar la selección |
| `Supr` o `Retroceso` | Borrar la selección |
| `Esc` | Quitar la selección |
| `Espacio` + arrastrar | Desplazar el lienzo con cualquier herramienta |
| Rueda / `Shift`+rueda | Desplazar en vertical / en horizontal |
| `Ctrl`+rueda | Zoom |
| Botón central o derecho + arrastrar | Desplazar |

En tabletas: un dedo desplaza y dos dedos desplazan y hacen zoom.

---

## Compilar desde el código

Requisitos: [Flutter](https://docs.flutter.dev/get-started/install) 3.47 o superior (canal estable) y las herramientas de cada plataforma:

| Plataforma | Herramientas | Comando |
|---|---|---|
| Android | Android SDK y Java 17 | `flutter build apk --release` |
| Linux | `clang`, `cmake`, `ninja`, `pkg-config`, GTK 3 (dev) | `flutter build linux --release` o `./tool/install_linux.sh` |
| Windows | Visual Studio 2022 con "Desarrollo de escritorio con C++" | `flutter build windows --release` |
| macOS | Xcode y CocoaPods | `flutter build macos --release` |

Windows solo se compila en Windows y macOS solo en una Mac. Por eso las versiones publicadas las compila [GitHub Actions](.github/workflows/build.yml).

Para desarrollar:
```bash
git clone https://github.com/RicardoMonroy/MisNotas.git
cd MisNotas
flutter pub get
flutter test
flutter run -d linux
```

En vez de `-d linux` puedes usar `-d windows`, `-d macos` o el id de tu dispositivo Android (`flutter devices` lo muestra).

### Regenerar las capturas de este README
```bash
SCREENSHOTS=1 flutter test test/docs_screenshots_test.dart
```
Las imágenes se guardan en `docs/screenshots/`.

### Publicar una versión
Sube un tag `v*`; el workflow compila las cuatro plataformas y crea el Release con los archivos. Por ejemplo:
```bash
git tag v0.1.0
```
```bash
git push origin v0.1.0
```

---

## Formato de archivo

Un cuaderno `.misnota` es un ZIP con:

- `document.json`: páginas, papel, trazos (puntos x, y, presión), figuras y textos.
- `assets/`: las imágenes y los PDFs importados.
- `thumbnail.png`: la miniatura que muestra la biblioteca.

Al eliminar un cuaderno, se mueve a la carpeta `.papelera/` dentro de la biblioteca, de donde se puede recuperar.

## Estructura del proyecto

```
lib/
  main.dart                 Arranque, tema, restauración del mapeo de tableta
  library/                  Biblioteca (carpetas, búsqueda, crear, importar PDF)
  editor/                   Editor: lienzo, herramientas, papel, texto, firmas, instrumentos
  ink/                      Trazos (perfect_freehand) y reconocimiento de figuras
  model/                    Cuaderno, páginas, papel y elementos (figuras, textos, imágenes)
  render/                   Dibujo de páginas, rasterizado de textos/LaTeX/PDF
  export/                   Exportación a PDF
  storage/                  Lectura y escritura de .misnota y de la biblioteca
  platform/                 Mapeo de tableta gráfica en Hyprland
tool/install_linux.sh       Instalador para Linux
docs/PLAN.md                Visión, decisiones y hoja de ruta
```

## Limitaciones conocidas

- El PDF exportado es **aplanado**: las páginas del PDF original van como imagen, así que su texto ya no se puede seleccionar.
- El ajuste del área de la tableta gráfica solo existe en Linux con Hyprland. En Windows y macOS se configura desde el driver de la tableta.
- En Linux con GTK, el ratón no reporta presión; el lápiz de la tableta sí.

## Licencia

[MIT](LICENSE) © Ricardo Monroy Rodríguez
