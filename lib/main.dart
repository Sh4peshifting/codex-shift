import 'package:flutter/material.dart';

void main() => runApp(const ShiftApp());

class ShiftApp extends StatelessWidget {
  const ShiftApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Codex Shift',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(colorSchemeSeed: const Color(0xff5154cc)),
      home: const Scaffold(body: Center(child: Text('Codex Shift'))),
    );
  }
}
