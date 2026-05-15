import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

class AnswerCard extends StatelessWidget {
  final double score;
  final String question;
  final String answer;
  final double fontSize;

  const AnswerCard({
    super.key,
    required this.score,
    required this.question,
    required this.answer,
    this.fontSize = 20,
  });

  void _copyToClipboard(BuildContext context) {
    Clipboard.setData(ClipboardData(text: answer));
    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('已复制到剪贴板!'),
        backgroundColor: Color(0xFF4CAF50),
        duration: Duration(seconds: 1),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: () => _copyToClipboard(context),
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        margin: const EdgeInsets.only(bottom: 8),
        decoration: BoxDecoration(
          color: const Color(0xCC0078D7),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: const Color(0xFF0078D7), width: 2),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '匹配度 ${(score * 100).toStringAsFixed(0)}% | ${question.length > 30 ? '${question.substring(0, 30)}...' : question}',
              style: TextStyle(
                color: Colors.lightBlue[100],
                fontSize: fontSize - 4,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              answer,
              style: TextStyle(
                color: Colors.white,
                fontSize: fontSize,
                fontWeight: FontWeight.bold,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
