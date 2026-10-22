# MisNotas — Visión y plan de desarrollo

> v0.2 · 2026-10-21 · decisiones cerradas en §0

## 0. Decisiones tomadas

| Tema | Decisión |
|---|---|
| Público | Uso personal (sin Play Store por ahora; APK instalado a mano) |
| Licencia | Código abierto (MIT) |
| Base | Desde cero con Flutter |
| Sincronización | Carpeta en Google Drive (ver §5.1) |
| Clase | Desde el **escritorio** con la UGEE, compartiendo pantalla en Teams/Zoom. La tableta Android no se proyecta. |

**Consecuencia:** el escritorio Linux + UGEE sube de prioridad. El modo presentación es para compartir ventana en Teams/Zoom, no para un segundo monitor.

## 1. Visión en una frase

Cuaderno digital a mano alzada, **minimalista por fuera y potente por dentro**, pensado para un profesor de matemáticas: escribir con stylus, explicar en clase, anotar y firmar PDFs. Android primero; Windows, macOS y Linux después, con soporte de primera clase para tabletas gráficas (UGEE S640).

## 2. Principios de producto

1. **La tinta manda.** Latencia mínima, trazo suave con presión. Si la tinta no se siente bien, nada más importa.
2. **Interfaz que desaparece.** Una barra flotante compacta; todo lo demás se esconde hasta que se necesita.
3. **Pocas funciones, muy bien hechas.** Cada función debe servir para tomar notas, dar clase o trabajar PDFs. Lo demás queda fuera.
4. **Tus archivos son tuyos.** Local primero, formato abierto, sin cuenta obligatoria, sin suscripción.
5. **Herramientas de matemáticas de primera clase**, no un añadido.

## 3. Lo mejor de cada app (qué tomamos)

| App | Qué tomamos |
|---|---|
| GoodNotes | Cuadernos con páginas, plantillas de papel, lazo para seleccionar y mover, organización simple en carpetas |
| Samsung Notes | Botón lateral del S Pen para borrar o seleccionar, sensación de tinta fluida |
| Notability | Lienzo continuo con scroll vertical, PDF + notas en el mismo documento |
| Noteshelf 3 | Estética cuidada, portadas, stickers, barra de herramientas personalizable |
| Nebo | Reconocimiento de figuras (dibujas un círculo a mano y se convierte en uno perfecto), editar con gestos (tachar para borrar) |
| OneNote | Lienzo infinito, cajas de texto en cualquier sitio |

**Qué NO tomamos (fuera de alcance):** grabación de audio sincronizada, colaboración en tiempo real, IA generativa, marketplace, cuentas en la nube propias.

## 4. Funciones por prioridad

### MVP (lo que hace que la uses a diario)
- **Tinta:** pluma, lápiz, marcador/resaltador; grosor, color, presión; borrador por trazo y por área; deshacer/rehacer.
- **Stylus:** solo el lápiz dibuja, el dedo hace scroll/zoom (palm rejection); botón del lápiz o punta trasera = borrador.
- **Lienzo:** modo **página** (A4, Carta, A5, 16:9 para pizarra) y modo **infinito**.
- **Papel:** blanco, rayado, cuadriculado (5 mm, 1 cm), puntos, milimétrico, plano cartesiano, isométrico, pentagrama. Color de fondo claro/oscuro. Márgenes configurables.
- **Lazo:** seleccionar, mover, escalar, rotar, cambiar color, copiar/pegar.
- **Biblioteca:** carpetas + cuadernos, miniaturas, buscar por nombre. Eliminar mueve a `.papelera/` dentro de la biblioteca.
- **Exportar:** PDF y PNG.
- **Guardado automático**, formato propio abierto.

### v1 (matemáticas y clase)
- **Figuras editables:** línea, flecha, rectángulo, círculo/elipse, triángulo, polígono, ejes; con manijas para editar.
- **Reconocimiento de figuras:** dibujas y mantienes el lápiz quieto → se convierte en figura limpia.
- **Instrumentos virtuales:** regla, transportador, compás, escuadra.
- **Cajas de texto** con formato básico y **fórmulas LaTeX** renderizadas.
- **Modo presentación:** puntero láser, tinta que se desvanece, pantalla completa sin interfaz, salida a segundo monitor/proyector.
- **Plantillas de clase:** hoja de ejercicios, plano cartesiano centrado, cuadrícula con columnas.
- **Imágenes y stickers** (biblioteca propia + importar).

### v2 (PDF)
- Abrir PDF, escribir encima, resaltar, subrayar, notas adhesivas.
- Insertar páginas en blanco entre páginas del PDF.
- **Modo firma:** guardar firmas, colocarlas, aplanar y exportar.
- Exportar PDF con anotaciones (aplanadas o como anotaciones estándar).

### v3 (escritorio + tableta gráfica)
- Builds de Windows, macOS y Linux.
- **Mapeo de tableta a ventana/lienzo** (ver §6).
- Atajos de teclado y teclas de la tableta (ExpressKeys).

### Más adelante (solo si hace falta)
- Reconocimiento de escritura a texto (ML Kit Digital Ink, en el dispositivo).
- Versión iPad.

## 5. Decisión técnica: Flutter

**Recomendación: Flutter (Dart).** Ya está instalado en tu equipo.

Por qué:
- Un solo código para Android, Windows, macOS, Linux (e iOS si algún día lo quieres).
- Motor de dibujo propio (Impeller/Skia): el lienzo se ve igual en todas las plataformas.
- Eventos de stylus con presión, inclinación, botón y tipo de dispositivo (lápiz, borrador, dedo).
- **Prueba de que funciona:** [Saber](https://github.com/saber-notes/saber) y [Butterfly](https://github.com/LinwoodDev/Butterfly) son apps de notas a mano hechas en Flutter, de código abierto y multiplataforma.

Alternativa evaluada: Kotlin Multiplatform + Compose con `androidx.ink` (la librería de tinta de Google). Gana en latencia en Android, pero `androidx.ink` no existe en escritorio y habría que reescribir el motor de tinta para Windows/Mac/Linux. Si la latencia de Flutter en tu Tab P11 Pro no convence, la salida es un **plugin nativo de Android** para la capa de "tinta húmeda" (front-buffer rendering), sin cambiar el resto de la app.

### Librerías candidatas (a validar)
| Necesidad | Paquete |
|---|---|
| Trazo suave con presión | `perfect_freehand` |
| PDF (ver y renderizar) | `pdfrx` (PDFium) |
| Exportar PDF | `pdf` |
| LaTeX | `flutter_math_fork` |
| Estado | `riverpod` o `provider` (decidir en Fase 0) |
| Archivos | `path_provider`, `file_picker` |

### 5.1 Sincronización con Google Drive
La app guarda cada cuaderno como un archivo en una **carpeta configurable**. La sincronización la hace una herramienta externa, no la app:
- **Linux:** `rclone bisync` (o `rclone mount`) contra la carpeta de Drive.
- **Android:** app de sincronización de carpetas (p. ej. Autosync for Google Drive o FolderSync).
- **Windows/macOS:** Google Drive para escritorio.

Un archivo por cuaderno evita conflictos de sincronización parcial. Si más adelante molesta depender de apps externas, se integra la API de Drive directamente.

### Formato de archivo
`.misnota` = ZIP con `document.json` (páginas, trazos como listas de puntos x/y/presión, figuras, textos) + carpeta `assets/` (imágenes, PDF original). Abierto, fácil de versionar y depurar.

## 6. El problema de la UGEE S640 (escritorio)

**Objetivo:** que el área completa de la tableta (6.5" × 4") corresponda a la ventana de la app o a la página actual, no a todo el monitor.

**Por qué es difícil:** el driver de la tableta mapea al escritorio a nivel del sistema operativo. Una app normal solo recibe coordenadas de pantalla. Si la app solo "reescala", el cursor sigue saliendo de la ventana.

**Estrategia por plataforma:**

| SO | Enfoque | Dificultad |
|---|---|---|
| **Linux (Hyprland, tu caso)** | La app llama a `hyprctl keyword input:tablet:region_position` / `region_size` con la geometría de su ventana; se actualiza al mover/redimensionar. En X11: `xinput set-prop ... "Coordinate Transformation Matrix"`. Con KDE/GNOME Wayland: config del compositor. | Baja en Hyprland |
| **Windows** | API **Wintab** (la soporta el driver UGEE): abrir un contexto cuya salida sea el rectángulo de la ventana. Alternativa: leer datos crudos del área de la tableta y mapearlos a la página. | Media (plugin nativo en C++) |
| **macOS** | Los eventos de tableta incluyen coordenadas absolutas de la tableta; la app puede usarlas directamente sobre la página. Si no basta, guiar al usuario al panel del driver UGEE. | Media-alta |

**Modo extra útil:** "tableta = página". El área de la tableta se ajusta a la página visible respetando la proporción (con bandas si no coincide), así ves dónde cae cada trazo.

**Primero hay que hacer una prueba técnica (spike)** en Linux con tu S640 antes de comprometer diseño.

## 7. Fases y hitos

| Fase | Contenido | Resultado que puedes probar |
|---|---|---|
| **0. Spike de tinta** ✅ código listo | Lienzo mínimo, trazos con presión, borrador, deshacer. Probar en Tab P11 Pro **y** en Linux con la S640 | Decides si la tinta se siente bien en ambos |
| **1. MVP** ✅ código listo | Biblioteca con carpetas y búsqueda, cuadernos con páginas y lienzo infinito, 9 papeles, zoom/desplazamiento, lazo (mover, escalar, color, copiar, borrar), autoguardado, exportar PDF/PNG, carpeta configurable. Pendiente: rotar con el lazo, deshacer cambios de página/papel | Usas la app a diario para tus notas |
| **2. Escritorio + UGEE** ✅ código listo (Hyprland) | Menú ⋮ → Tableta gráfica: pantalla completa / ventana / página, respetando la proporción de la tableta; restaura el mapeo al salir o al siguiente arranque si la app se cayó. Sin barra de título GTK fuera de GNOME. Pendiente: Windows (Wintab), macOS, X11 | Escribes con la S640 en Linux mapeada a la ventana |
| **3. Matemáticas y clase** ✅ código listo | Figuras editables + reconocimiento; texto con LaTeX; stickers e imágenes; láser, tinta temporal y modo presentación (F5); regla, escuadra y transportador con ajuste al borde. El compás es la figura Círculo (centro + radio). Pendiente: plantillas de clase | Das clase por Teams/Zoom con la app |
| **4. PDF** ✅ código listo | Importar PDF como cuaderno (fondo por página), anotar/resaltar, páginas en blanco entre páginas del PDF, notas adhesivas, firmas guardadas en `.misnotas/firmas.json` de la biblioteca, exportar PDF aplanado (fondo rasterizado a 4×). Pendiente: resaltado que se ajusta al texto, exportar como anotaciones PDF estándar | Anotas y firmas documentos |
| **5. Pulido** 🟡 en curso | Hecho: herramienta Mover, borrar página, ícono y nombre, instalador Linux (`tool/install_linux.sh`), tema oscuro, plantilla al crear cuaderno, indicador de página, color/grosor recordados, carga 6× más rápida y guardado fuera del hilo de UI. Pendiente: Windows (Wintab), macOS, accesibilidad | Versión 1.0 |

La Fase 0 es la puerta de decisión: si la latencia no convence, se añade el plugin nativo de Android antes de seguir.

## 8. Diseño de interfaz (borrador)

- **Biblioteca:** cuadrícula de cuadernos con portada, carpetas arriba, botón "+" flotante.
- **Editor:** pantalla completa con la página. Barra flotante arrastrable con: herramientas (pluma, resaltador, borrador, lazo, figuras, texto), 3–5 colores favoritos, grosor. Arriba, mínimo: volver, título, deshacer/rehacer, menú.
- Tema claro/oscuro, tipografía limpia, Material 3 con identidad propia.

## 9. Riesgos

| Riesgo | Mitigación |
|---|---|
| Latencia de tinta en Flutter/Android | Spike en Fase 0; plugin nativo si hace falta |
| Rendimiento con miles de trazos / PDFs grandes | Cachear páginas como imagen, dibujar solo lo visible |
| Mapeo de tableta distinto en cada SO | Spike por plataforma; Linux primero |
| Alcance que crece sin control | Este documento: lo que no está aquí no entra sin decidirlo |

## 10. Preguntas abiertas

Ninguna por ahora. Las respuestas de la v0.1 están en §0.
