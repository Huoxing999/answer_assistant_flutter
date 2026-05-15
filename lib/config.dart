class AppConfig {
  // Screen capture polling interval
  static const Duration pollInterval = Duration(milliseconds: 500);

  // Perceptual hash change detection threshold (Hamming distance)
  static const int changeThreshold = 2;

  // Fuzzy matching
  static const double matchThreshold = 0.35;
  static const int maxResults = 3;

  // UI
  static const double defaultFontSize = 20.0;

  // Default question/answer column indices (0-based)
  static const int defaultQuestionCol = 1;
  static const int defaultAnswerCol = 2;

  // Minimum OCR text length to trigger matching
  static const int minOcrTextLength = 3;
}
