import 'dart:ui';

import 'package:flutter/material.dart';

import 'library/library_screen.dart';
import 'platform/tablet_mapper.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await TabletMapper.instance.recoverFromCrash();
  runApp(const MisNotasApp());
}

class MisNotasApp extends StatefulWidget {
  const MisNotasApp({super.key});

  @override
  State<MisNotasApp> createState() => _MisNotasAppState();
}

class _MisNotasAppState extends State<MisNotasApp> {
  // Al cerrar la ventana, devolver la tableta a su mapeo original.
  late final _lifecycle = AppLifecycleListener(
    onExitRequested: () async {
      await TabletMapper.instance.restore();
      return AppExitResponse.exit;
    },
  );

  @override
  void initState() {
    super.initState();
    _lifecycle;
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'MisNotas',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(colorSchemeSeed: const Color(0xFF2F6FEB), useMaterial3: true),
      darkTheme: ThemeData(colorSchemeSeed: const Color(0xFF2F6FEB), useMaterial3: true, brightness: Brightness.dark),
      themeMode: ThemeMode.system,
      home: const LibraryScreen(),
    );
  }
}
