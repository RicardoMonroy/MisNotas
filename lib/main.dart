import 'package:flutter/material.dart';

import 'library/library_screen.dart';

void main() => runApp(const MisNotasApp());

class MisNotasApp extends StatelessWidget {
  const MisNotasApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'MisNotas',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(colorSchemeSeed: const Color(0xFF2F6FEB), useMaterial3: true),
      home: const LibraryScreen(),
    );
  }
}
