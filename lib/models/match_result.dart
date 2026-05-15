class MatchResult {
  final double score;
  final String question;
  final String answer;

  const MatchResult({
    required this.score,
    required this.question,
    required this.answer,
  });

  @override
  String toString() =>
      'MatchResult(score: ${(score * 100).toStringAsFixed(0)}%, question: $question)';
}
