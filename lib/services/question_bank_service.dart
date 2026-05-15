import 'dart:convert' show utf8;
import 'dart:io';
import 'dart:math';

import 'package:csv/csv.dart';
import 'package:flutter/services.dart';
import 'package:spreadsheet_decoder/spreadsheet_decoder.dart';

import '../config.dart';
import '../models/match_result.dart';

class QuestionEntry {
  final String question;
  final String answer;
  const QuestionEntry(this.question, this.answer);
}

class QuestionBankService {
  static final QuestionBankService _instance = QuestionBankService._internal();
  static const MethodChannel _spreadsheetChannel =
      MethodChannel('com.example.answer_assistant/spreadsheet');

  factory QuestionBankService() => _instance;
  QuestionBankService._internal();

  String? _filePath;
  int _questionCol = AppConfig.defaultQuestionCol;
  int _answerCol = AppConfig.defaultAnswerCol;
  final List<QuestionEntry> _questions = [];
  final Map<String, List<int>> _index = {};
  bool _isLoaded = false;

  bool get isLoaded => _isLoaded;
  int get questionCount => _questions.length;
  String? get filePath => _filePath;
  int get questionCol => _questionCol;
  int get answerCol => _answerCol;

  // ---- File reading ----

  static Future<(List<String>, List<List<String>>)> _readXlsx(String path) async {
    final bytes = File(path).readAsBytesSync();
    final decoder = SpreadsheetDecoder.decodeBytes(bytes);
    if (decoder.tables.isEmpty) return (<String>[], <List<String>>[]);
    final table = decoder.tables.values.first;
    final rows = table.rows
        .map((row) => row.map((cell) => cell?.toString().trim() ?? '').toList())
        .toList();
    if (rows.isEmpty) return (<String>[], <List<String>>[]);
    final headers = rows.first;
    final data = rows.sublist(1);
    return (headers, data);
  }

  static Future<(List<String>, List<List<String>>)> _readCsv(String path) async {
    final content = File(path).readAsStringSync(encoding: utf8);
    final rows = const CsvToListConverter().convert(content, eol: '\n');
    if (rows.isEmpty) return (<String>[], <List<String>>[]);
    final headers = rows.first.map((c) => c.toString().trim()).toList();
    final data = rows.sublist(1).map((row) => row.map((c) => c.toString().trim()).toList()).toList();
    return (headers, data);
  }

  static Future<(List<String>, List<List<String>>)> _readXls(String path) async {
    final result = await _spreadsheetChannel.invokeMethod<Map<dynamic, dynamic>>(
      'readXls',
      {'path': path},
    );
    if (result == null) {
      return (<String>[], <List<String>>[]);
    }

    final headers = ((result['headers'] as List?) ?? const [])
        .map((e) => e?.toString() ?? '')
        .toList();

    final rows = ((result['rows'] as List?) ?? const [])
        .map((row) => ((row as List?) ?? const [])
            .map((cell) => cell?.toString() ?? '')
            .toList())
        .toList();

    return (headers, rows);
  }

  static Future<(List<String>, List<List<String>>)> readSpreadsheet(String path) async {
    final ext = path.split('.').last.toLowerCase();
    if (ext == 'csv') return _readCsv(path);
    if (ext == 'xlsx') return _readXlsx(path);
    if (ext == 'xls') return _readXls(path);
    throw UnsupportedError('不支持的文件格式: $ext');
  }

  // ---- Tokenization (faithful port of Python _tokenize) ----

  static final _splitPattern = RegExp(r'[^一-鿿\w]+');
  static final _alphanumericPattern = RegExp(r'^[a-zA-Z0-9]+$');

  List<String> _tokenize(String text) {
    final parts = text.split(_splitPattern);
    final keywords = <String>[];
    for (final part in parts) {
      if (part.length < 2) continue;
      if (_alphanumericPattern.hasMatch(part)) {
        keywords.add(part.toLowerCase());
        continue;
      }
      // Chinese sliding window n-grams: prefer 3, then 2, then 4
      for (final n in [3, 2, 4]) {
        if (n > part.length) continue;
        for (var i = 0; i <= part.length - n; i++) {
          keywords.add(part.substring(i, i + n));
        }
      }
    }
    return keywords;
  }

  // ---- Loading ----

  Future<void> loadFromPath(String path, {required int questionCol, required int answerCol}) async {
    _filePath = path;
    _questionCol = questionCol;
    _answerCol = answerCol;
    _questions.clear();
    _index.clear();

    final (headers, rows) = await readSpreadsheet(path);
    if (headers.isEmpty) return;

    for (final row in rows) {
      if (row.length <= max(questionCol, answerCol)) continue;
      final question = row[questionCol].trim();
      final answer = row[answerCol].trim();
      if (question.isEmpty) continue;

      final idx = _questions.length;
      _questions.add(QuestionEntry(question, answer));
      for (final kw in _tokenize(question)) {
        _index.putIfAbsent(kw, () => []).add(idx);
      }
    }
    _isLoaded = true;
  }

  // ---- Fuzzy matching (faithful port of Python SequenceMatcher) ----

  /// Longest Common Subsequence length via DP (space-optimized two-row)
  static int _lcsLength(String s1, String s2) {
    final m = s1.length;
    final n = s2.length;
    var prev = List<int>.filled(n + 1, 0);
    var curr = List<int>.filled(n + 1, 0);
    for (var i = 1; i <= m; i++) {
      for (var j = 1; j <= n; j++) {
        if (s1[i - 1] == s2[j - 1]) {
          curr[j] = prev[j - 1] + 1;
        } else {
          curr[j] = max(prev[j], curr[j - 1]);
        }
      }
      final temp = prev;
      prev = curr;
      curr = temp;
      curr.fillRange(0, n + 1, 0);
    }
    return prev[n];
  }

  /// SequenceMatcher.ratio() equivalent: 2 * LCS / (len1 + len2)
  static double _sequenceMatcherRatio(String s1, String s2) {
    if (s1.isEmpty && s2.isEmpty) return 1.0;
    if (s1.isEmpty || s2.isEmpty) return 0.0;
    return 2.0 * _lcsLength(s1, s2) / (s1.length + s2.length);
  }

  List<MatchResult> match(
    String ocrText, {
    double? threshold,
    int? maxResults,
  }) {
    if (!_isLoaded || _questions.isEmpty) return [];
    threshold ??= AppConfig.matchThreshold;
    maxResults ??= AppConfig.maxResults;

    final keywords = _tokenize(ocrText);
    if (keywords.isEmpty) return [];

    // Collect candidate indices via inverted index
    final candidateIndices = <int>{};
    for (final kw in keywords) {
      final idxs = _index[kw];
      if (idxs != null) candidateIndices.addAll(idxs);
    }

    // Fallback: scan all questions if no index matches
    if (candidateIndices.isEmpty) {
      candidateIndices.addAll(Iterable.generate(_questions.length));
    }

    final textClean = ocrText.replaceAll(' ', '').replaceAll('\n', '');
    final results = <MatchResult>[];

    for (final idx in candidateIndices) {
      final entry = _questions[idx];
      final qClean = entry.question.replaceAll(' ', '').replaceAll('\n', '');
      final score = _sequenceMatcherRatio(textClean, qClean);
      if (score >= threshold) {
        results.add(MatchResult(score: score, question: entry.question, answer: entry.answer));
      }
    }

    results.sort((a, b) => b.score.compareTo(a.score));
    return results.take(maxResults).toList();
  }

  // ---- Column headers ----

  static Future<List<String>> getColumnHeaders(String path) async {
    final (headers, _) = await readSpreadsheet(path);
    return List.generate(headers.length, (i) {
      final h = headers[i];
      return h.isEmpty ? '第${i + 1}列' : h;
    });
  }

  // ---- Preview data ----

  static Future<List<List<String>>> previewData(String path, {int maxRows = 5}) async {
    final (_, rows) = await readSpreadsheet(path);
    return rows.take(maxRows).toList();
  }
}
