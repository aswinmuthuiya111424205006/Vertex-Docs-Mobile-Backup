import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vertexdoxs/features/pdf_intelligence/models/ai_question_model.dart';
import 'package:vertexdoxs/features/pdf_intelligence/screens/ai_question_generator_screen.dart';

void main() {
  test('QuestionType supports all 9 core educational assessment types', () {
    final expected = [
      QuestionType.multipleChoice,
      QuestionType.trueFalse,
      QuestionType.fillInTheBlanks,
      QuestionType.shortAnswer,
      QuestionType.longAnswer,
      QuestionType.matchTheFollowing,
      QuestionType.assertionReason,
      QuestionType.numerical,
      QuestionType.conceptual,
    ];
    for (final t in expected) {
      expect(QuestionType.fromString(t.apiValue), t);
    }
    expect(QuestionDifficulty.fromString('MIXED'), QuestionDifficulty.mixed);
  });

  testWidgets(
    'AiQuestionGeneratorScreen renders upgraded settings, types, and primary action',
    (tester) async {
      await tester.pumpWidget(
        const MaterialApp(home: AiQuestionGeneratorScreen()),
      );

      expect(find.text('AI Question Generator'), findsOneWidget);
      expect(find.text('Generate Verified Questions'), findsOneWidget);
      expect(find.text('Fill in Blanks'), findsOneWidget);
      expect(find.text('Assertion & Reason'), findsOneWidget);
      expect(find.text('Numerical'), findsOneWidget);
    },
  );
}
