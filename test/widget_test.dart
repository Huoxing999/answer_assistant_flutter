import 'package:flutter_test/flutter_test.dart';

import 'package:answer_assistant/main.dart';

void main() {
  testWidgets('App launches', (WidgetTester tester) async {
    await tester.pumpWidget(const AnswerAssistantApp());
    expect(find.text('答题参考助手'), findsOneWidget);
  });
}
