import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;
import 'package:permission_handler/permission_handler.dart';

import '../editor/editor_screen.dart';
import '../model/elements.dart';
import '../model/notebook.dart';
import '../model/paper.dart';
import '../render/raster.dart';
import '../storage/library.dart';

class LibraryScreen extends StatefulWidget {
  const LibraryScreen({super.key});

  @override
  State<LibraryScreen> createState() => _LibraryScreenState();
}

class _LibraryScreenState extends State<LibraryScreen> {
  Directory? _root;
  Directory? _dir;
  String _query = '';
  List<Directory> _folders = [];
  List<File> _notebooks = [];

  /// Miniaturas por ruta + fecha de modificación (se invalidan al guardar).
  final Map<String, Future<Uint8List?>> _thumbs = {};

  @override
  void initState() {
    super.initState();
    _init();
  }

  Future<void> _init() async {
    final root = await Library.root();
    setState(() {
      _root = root;
      _dir = root;
    });
    await _refresh();
  }

  Future<void> _refresh() async {
    final dir = _dir;
    if (dir == null) return;
    final r = await Library.list(dir, query: _query);
    if (!mounted) return;
    setState(() {
      _folders = r.folders;
      _notebooks = r.notebooks;
    });
  }

  Future<Uint8List?> _thumb(File f) {
    final key = '${f.path}|${f.statSync().modified.millisecondsSinceEpoch}';
    return _thumbs.putIfAbsent(key, () => Library.thumbnail(f));
  }

  void _open(Directory d) {
    setState(() {
      _dir = d;
      _query = '';
    });
    _refresh();
  }

  Future<void> _openNotebook(File f, [Notebook? fresh]) async {
    Notebook nb;
    try {
      nb = fresh ?? await Library.load(f);
    } catch (e) {
      _snack('No se pudo abrir "${Library.titleOf(f)}": $e');
      return;
    }
    if (!mounted) return;
    await Navigator.of(context).push(MaterialPageRoute(builder: (_) => EditorScreen(file: f, notebook: nb)));
    _refresh();
  }

  void _snack(String msg) {
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  Future<void> _create() async {
    final choice = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (c) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(leading: const Icon(Icons.menu_book_outlined), title: const Text('Cuaderno con páginas'), onTap: () => Navigator.pop(c, 'paged')),
            ListTile(leading: const Icon(Icons.all_inclusive), title: const Text('Lienzo infinito'), onTap: () => Navigator.pop(c, 'infinite')),
            ListTile(leading: const Icon(Icons.picture_as_pdf_outlined), title: const Text('Importar PDF'), onTap: () => Navigator.pop(c, 'pdf')),
            ListTile(leading: const Icon(Icons.create_new_folder_outlined), title: const Text('Carpeta'), onTap: () => Navigator.pop(c, 'folder')),
          ],
        ),
      ),
    );
    if (choice == null || !mounted) return;
    if (choice == 'pdf') return _importPdf();
    if (choice == 'folder') {
      final name = await _askName('Nueva carpeta', '');
      if (name == null) return;
      try {
        await Directory(p.join(_dir!.path, Library.sanitize(name))).create();
      } catch (e) {
        _snack('No se pudo crear la carpeta: $e');
      }
      return _refresh();
    }
    final infinite = choice == 'infinite';
    final created = await _askNew(infinite);
    if (created == null) return;
    final (name, style) = created;
    final file = Library.freeNotebookFile(_dir!, name);
    final nb = Notebook.create(infinite: infinite, style: style);
    try {
      await Library.save(file, nb);
    } catch (e) {
      _snack('No se pudo crear: $e');
      return;
    }
    await _openNotebook(file, nb);
  }

  /// Crea un cuaderno con una página por cada página del PDF (el PDF queda de fondo).
  Future<void> _importPdf() async {
    try {
      final f = await FilePicker.pickFile(type: FileType.custom, allowedExtensions: const ['pdf']);
      if (f == null) return;
      final bytes = await f.xFile.readAsBytes();
      final doc = await RasterCache.openPdf(bytes);
      final id = ImageElement.newId();
      final nb = Notebook(
        infinite: false,
        pdfs: {id: bytes},
        pages: [
          for (var i = 0; i < doc.pages.length; i++)
            NotePage(
              style: const PaperStyle(pattern: PaperPattern.blank),
              pdf: (id: id, index: i),
              customSize: Size(doc.pages[i].width, doc.pages[i].height),
            ),
        ],
      );
      await doc.dispose();
      if (nb.pages.isEmpty) throw const FormatException('El PDF no tiene páginas');
      final file = Library.freeNotebookFile(_dir!, p.basenameWithoutExtension(f.name));
      await Library.save(file, nb);
      await _openNotebook(file, nb);
    } catch (e) {
      _snack('No se pudo importar el PDF: $e');
    }
  }

  /// Nombre + plantilla de papel del cuaderno nuevo (la última elegida se recuerda).
  Future<(String, PaperStyle)?> _askNew(bool infinite) async {
    var style = await Library.lastStyle();
    if (!mounted) return null;
    final ctrl = TextEditingController(text: infinite ? 'Lienzo' : 'Cuaderno');
    ctrl.selection = TextSelection(baseOffset: 0, extentOffset: ctrl.text.length);
    final result = await showDialog<(String, PaperStyle)>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, setD) {
          void submit() {
            if (ctrl.text.trim().isEmpty) return;
            Navigator.pop(c, (ctrl.text.trim(), style));
          }

          return AlertDialog(
            title: Text(infinite ? 'Nuevo lienzo' : 'Nuevo cuaderno'),
            content: SizedBox(
              width: 420,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  TextField(
                    controller: ctrl,
                    autofocus: true,
                    decoration: const InputDecoration(labelText: 'Nombre'),
                    onSubmitted: (_) => submit(),
                  ),
                  const SizedBox(height: 16),
                  Text('Papel', style: Theme.of(c).textTheme.labelLarge),
                  const SizedBox(height: 6),
                  Wrap(spacing: 6, runSpacing: 4, children: [
                    for (final pt in PaperPattern.values)
                      ChoiceChip(label: Text(pt.label), selected: style.pattern == pt, onSelected: (_) => setD(() => style = style.copyWith(pattern: pt))),
                  ]),
                  if (!infinite) ...[
                    const SizedBox(height: 12),
                    Wrap(spacing: 6, runSpacing: 4, children: [
                      for (final f in PageFormat.all)
                        ChoiceChip(label: Text(f.label), selected: style.format == f.key, onSelected: (_) => setD(() => style = style.copyWith(format: f.key))),
                    ]),
                  ],
                  const SizedBox(height: 4),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Fondo oscuro (pizarra)'),
                    value: style.dark,
                    onChanged: (v) => setD(() => style = style.copyWith(dark: v)),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(c), child: const Text('Cancelar')),
              FilledButton(onPressed: submit, child: const Text('Crear')),
            ],
          );
        },
      ),
    );
    if (result != null) await Library.setLastStyle(result.$2);
    return result;
  }

  Future<String?> _askName(String title, String initial) {
    final ctrl = TextEditingController(text: initial)..selection = TextSelection(baseOffset: 0, extentOffset: initial.length);
    return showDialog<String>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(title),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          decoration: const InputDecoration(labelText: 'Nombre'),
          onSubmitted: (v) => Navigator.pop(c, v.trim().isEmpty ? null : v.trim()),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c), child: const Text('Cancelar')),
          FilledButton(
            onPressed: () => Navigator.pop(c, ctrl.text.trim().isEmpty ? null : ctrl.text.trim()),
            child: const Text('Aceptar'),
          ),
        ],
      ),
    );
  }

  Future<void> _itemMenu(FileSystemEntity e, Offset globalPos) async {
    final v = await showMenu<String>(
      context: context,
      position: RelativeRect.fromLTRB(globalPos.dx, globalPos.dy, globalPos.dx, globalPos.dy),
      items: const [
        PopupMenuItem(value: 'rename', child: ListTile(leading: Icon(Icons.edit_outlined), title: Text('Renombrar'))),
        PopupMenuItem(value: 'trash', child: ListTile(leading: Icon(Icons.delete_outline), title: Text('Mover a la papelera'))),
      ],
    );
    if (v == 'rename') {
      final name = await _askName('Renombrar', Library.titleOf(e));
      if (name == null) return;
      try {
        await Library.rename(e, name);
      } catch (err) {
        _snack('No se pudo renombrar: $err');
      }
    } else if (v == 'trash') {
      try {
        await Library.moveToTrash(e);
        _snack('"${Library.titleOf(e)}" movido a la papelera (.papelera en la biblioteca)');
      } catch (err) {
        _snack('No se pudo mover a la papelera: $err');
      }
    }
    _refresh();
  }

  Future<void> _settings() async {
    await showDialog<void>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Ajustes'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Carpeta de la biblioteca'),
            const SizedBox(height: 4),
            SelectableText(_root?.path ?? '', style: Theme.of(context).textTheme.bodySmall),
            const SizedBox(height: 12),
            const Text(
              'Para sincronizar con Google Drive, elige una carpeta que sincronices '
              'con rclone (Linux), Google Drive para escritorio o una app como FolderSync (Android).',
              style: TextStyle(fontSize: 13),
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c), child: const Text('Cerrar')),
          FilledButton(
            onPressed: () async {
              Navigator.pop(c);
              await _chooseRoot();
            },
            child: const Text('Cambiar carpeta'),
          ),
        ],
      ),
    );
  }

  Future<void> _chooseRoot() async {
    if (Platform.isAndroid && !await Permission.manageExternalStorage.request().isGranted) {
      _snack('Sin permiso de acceso a archivos no se puede usar una carpeta compartida');
      return;
    }
    final path = await FilePicker.getDirectoryPath(dialogTitle: 'Carpeta de la biblioteca');
    if (path == null) return;
    try {
      final probe = File(p.join(path, '.misnotas-probe'));
      await probe.writeAsString('ok');
      await probe.delete();
    } catch (e) {
      _snack('No se puede escribir en esa carpeta: $e');
      return;
    }
    await Library.setRoot(path);
    await _init();
  }

  @override
  Widget build(BuildContext context) {
    final root = _root, dir = _dir;
    final atRoot = root == null || dir == null || p.equals(root.path, dir.path);
    return PopScope(
      canPop: atRoot,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && dir != null) _open(dir.parent);
      },
      child: Scaffold(
        appBar: AppBar(
          leading: atRoot ? null : IconButton(icon: const Icon(Icons.arrow_back), onPressed: () => _open(dir.parent)),
          title: Text(atRoot ? 'MisNotas' : Library.titleOf(dir)),
          actions: [
            SizedBox(
              width: 220,
              child: TextField(
                decoration: const InputDecoration(
                  hintText: 'Buscar',
                  prefixIcon: Icon(Icons.search),
                  border: InputBorder.none,
                ),
                onChanged: (v) {
                  _query = v;
                  _refresh();
                },
              ),
            ),
            IconButton(tooltip: 'Ajustes', icon: const Icon(Icons.settings_outlined), onPressed: _settings),
          ],
        ),
        floatingActionButton: FloatingActionButton(
          tooltip: 'Nuevo',
          onPressed: dir == null ? null : _create,
          child: const Icon(Icons.add),
        ),
        body: dir == null
            ? const Center(child: CircularProgressIndicator())
            : (_folders.isEmpty && _notebooks.isEmpty)
                ? Center(child: Text(_query.isEmpty ? 'Toca + para crear tu primer cuaderno' : 'Sin resultados'))
                : GridView.extent(
                    padding: const EdgeInsets.all(20),
                    maxCrossAxisExtent: 180,
                    mainAxisSpacing: 20,
                    crossAxisSpacing: 20,
                    childAspectRatio: 0.72,
                    children: [
                      for (final f in _folders) _folderCard(f),
                      for (final n in _notebooks) _notebookCard(n),
                    ],
                  ),
      ),
    );
  }

  Widget _card({required Widget preview, required String title, String? subtitle, required VoidCallback onTap, required FileSystemEntity entity}) {
    return GestureDetector(
      onSecondaryTapUp: (d) => _itemMenu(entity, d.globalPosition),
      onLongPressStart: (d) => _itemMenu(entity, d.globalPosition),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Material(
                elevation: 1,
                borderRadius: BorderRadius.circular(10),
                clipBehavior: Clip.antiAlias,
                color: Theme.of(context).colorScheme.surfaceContainerLow,
                child: SizedBox.expand(child: preview),
              ),
            ),
            const SizedBox(height: 6),
            Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: Theme.of(context).textTheme.titleSmall),
            if (subtitle != null) Text(subtitle, style: Theme.of(context).textTheme.bodySmall),
          ],
        ),
      ),
    );
  }

  Widget _folderCard(Directory d) => _card(
        entity: d,
        preview: Icon(Icons.folder_outlined, size: 56, color: Theme.of(context).colorScheme.primary),
        title: Library.titleOf(d),
        onTap: () => _open(d),
      );

  Widget _notebookCard(File f) {
    final modified = f.statSync().modified;
    return _card(
      entity: f,
      preview: FutureBuilder<Uint8List?>(
        future: _thumb(f),
        builder: (_, snap) => snap.data == null
            ? const Icon(Icons.description_outlined, size: 48)
            : Image.memory(snap.data!, fit: BoxFit.cover, alignment: Alignment.topCenter),
      ),
      title: Library.titleOf(f),
      subtitle: '${modified.day}/${modified.month}/${modified.year}',
      onTap: () => _openNotebook(f),
    );
  }
}
