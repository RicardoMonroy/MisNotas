import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../model/notebook.dart';
import '../model/paper.dart';

const notebookExt = '.misnota';

/// La biblioteca es una carpeta normal: subcarpetas = carpetas, un archivo
/// `.misnota` por cuaderno. Así cualquier herramienta (rclone, Drive, FolderSync)
/// puede sincronizarla.
class Library {
  static const _prefKey = 'libraryPath';

  static Future<Directory> root() async {
    final prefs = await SharedPreferences.getInstance();
    final custom = prefs.getString(_prefKey);
    final dir = custom != null
        ? Directory(custom)
        : Directory(p.join((await getApplicationDocumentsDirectory()).path, 'MisNotas'));
    await dir.create(recursive: true);
    return dir;
  }

  static Future<void> setRoot(String path) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_prefKey, path);
  }

  static const _styleKey = 'lastPaperStyle';

  static Future<PaperStyle> lastStyle() async {
    final raw = (await SharedPreferences.getInstance()).getString(_styleKey);
    return raw == null ? const PaperStyle() : PaperStyle.fromJson(jsonDecode(raw) as Map<String, dynamic>);
  }

  static Future<void> setLastStyle(PaperStyle s) async =>
      (await SharedPreferences.getInstance()).setString(_styleKey, jsonEncode(s.toJson()));

  static String titleOf(FileSystemEntity e) => p.basenameWithoutExtension(e.path);

  /// Carpetas y cuadernos de [dir]; con [query] busca en toda la subcarpeta.
  static Future<({List<Directory> folders, List<File> notebooks})> list(Directory dir, {String query = ''}) async {
    final folders = <Directory>[];
    final notebooks = <File>[];
    final q = query.trim().toLowerCase();
    await for (final e in dir.list(recursive: q.isNotEmpty, followLinks: false)) {
      final name = p.basename(e.path);
      if (p.split(p.relative(e.path, from: dir.path)).any((part) => part.startsWith('.'))) continue;
      if (q.isNotEmpty && !titleOf(e).toLowerCase().contains(q)) continue;
      if (e is Directory && q.isEmpty) {
        folders.add(e);
      } else if (e is File && name.endsWith(notebookExt)) {
        notebooks.add(e);
      }
    }
    folders.sort((a, b) => titleOf(a).toLowerCase().compareTo(titleOf(b).toLowerCase()));
    final modified = {for (final f in notebooks) f.path: f.statSync().modified};
    notebooks.sort((a, b) => modified[b.path]!.compareTo(modified[a.path]!));
    return (folders: folders, notebooks: notebooks);
  }

  /// Nombre de archivo libre: "Título", "Título (2)", …
  static File freeNotebookFile(Directory dir, String title) {
    final clean = sanitize(title);
    var f = File(p.join(dir.path, '$clean$notebookExt'));
    for (var i = 2; f.existsSync(); i++) {
      f = File(p.join(dir.path, '$clean ($i)$notebookExt'));
    }
    return f;
  }

  static String sanitize(String name) {
    final s = name.replaceAll(RegExp(r'[<>:"/\\|?*\x00-\x1F]'), '').trim();
    return s.isEmpty ? 'Sin título' : s;
  }

  static Future<Notebook> load(File file) async {
    final path = file.path;
    // Descomprimir y decodificar JSON fuera del hilo de la interfaz.
    final (json, assets) = await Isolate.run(() {
      final archive = ZipDecoder().decodeBytes(File(path).readAsBytesSync());
      final doc = archive.findFile('document.json');
      if (doc == null) throw const FormatException('Archivo sin document.json');
      final assets = {
        for (final f in archive.files)
          if (f.isFile && f.name.startsWith('assets/')) f.name.substring(7): f.content,
      };
      return (jsonDecode(utf8.decode(doc.content)) as Map<String, dynamic>, assets);
    });
    return Notebook.fromJson(json, assets);
  }

  /// Escribe en un temporal y renombra: si algo falla a medias, el archivo
  /// anterior queda intacto.
  static Future<void> save(File file, Notebook nb, {Uint8List? thumbnail}) async {
    // toJson aquí (los trazos tienen objetos nativos); codificar y comprimir en un isolate.
    final json = nb.toJson();
    final assets = {for (final i in nb.images) i.id: i.bytes, ...nb.pdfs};
    final path = file.path;
    await Isolate.run(() {
      final archive = Archive()..add(ArchiveFile.string('document.json', jsonEncode(json)));
      if (thumbnail != null) archive.add(ArchiveFile.bytes('thumbnail.png', thumbnail));
      for (final a in assets.entries) {
        archive.add(ArchiveFile.bytes('assets/${a.key}', a.value));
      }
      final tmp = File('$path.tmp');
      tmp.writeAsBytesSync(ZipEncoder().encodeBytes(archive), flush: true);
      tmp.renameSync(path);
    });
  }

  static Future<Uint8List?> thumbnail(File file) async {
    try {
      final archive = ZipDecoder().decodeBytes(await file.readAsBytes());
      return archive.findFile('thumbnail.png')?.content;
    } catch (_) {
      return null;
    }
  }

  /// "Eliminar" mueve a `.papelera/` dentro de la biblioteca (recuperable).
  static Future<void> moveToTrash(FileSystemEntity e) async {
    final trash = Directory(p.join((await root()).path, '.papelera'));
    await trash.create(recursive: true);
    final stamp = DateTime.now().millisecondsSinceEpoch;
    await e.rename(p.join(trash.path, '${p.basenameWithoutExtension(e.path)}-$stamp${p.extension(e.path)}'));
  }

  static Future<FileSystemEntity> rename(FileSystemEntity e, String newTitle) async {
    final ext = e is File ? notebookExt : '';
    final target = p.join(p.dirname(e.path), '${sanitize(newTitle)}$ext');
    if (target == e.path) return e;
    if (FileSystemEntity.typeSync(target) != FileSystemEntityType.notFound) {
      throw FileSystemException('Ya existe un elemento con ese nombre', target);
    }
    return e.rename(target);
  }
}
