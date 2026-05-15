import 'package:flutter/material.dart';

import 'screens/home_screen.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const AnswerAssistantApp());
}

class AnswerAssistantApp extends StatelessWidget {
  const AnswerAssistantApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: '答题参考助手',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        brightness: Brightness.dark,
        primaryColor: const Color(0xFF0078D7),
        scaffoldBackgroundColor: const Color(0xFF1e1e1e),
        colorScheme: const ColorScheme.dark(
          primary: Color(0xFF0078D7),
          surface: Color(0xFF1e1e1e),
        ),
        appBarTheme: const AppBarTheme(
          backgroundColor: Color(0xFF1e1e1e),
          elevation: 0,
        ),
      ),
      home: const HomeScreen(),
    );
  }
}
