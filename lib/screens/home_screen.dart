import 'dart:async';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../config.dart';
import '../models/match_result.dart';
import '../services/capture_bridge_service.dart';
import '../services/ocr_service.dart';
import '../services/question_bank_service.dart';
import '../widgets/answer_card.dart';
import '../widgets/debug_console.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  final _qbService = QuestionBankService();
  final _ocrService = OcrService();
  final _captureService = CaptureBridgeService();

  bool _isCapturing = false;
  bool _isLoading = false;
  String _statusText = '未启动';
  String _currentQuestion = '';
  List<MatchResult> _matchResults = [];
  double _fontSize = AppConfig.defaultFontSize;
  String? _lastText;
  StreamSubscription? _captureSubscription;

  String? _filePath;
  int _questionCol = AppConfig.defaultQuestionCol;
  int _answerCol = AppConfig.defaultAnswerCol;
  List<String> _headers = [];
  List<List<String>> _previewRows = [];
  bool _debugEnabled = false;

  @override
  void initState() {
    super.initState();
    _initApp();
  }

  Future<void> _initApp() async {
    setState(() => _isLoading = true);
    try {
      await _ocrService.initialize();

      final prefs = await SharedPreferences.getInstance();
      _fontSize = prefs.getDouble('font_size') ?? AppConfig.defaultFontSize;
      _filePath = prefs.getString('bank_path');
      _questionCol = prefs.getInt('question_col') ?? AppConfig.defaultQuestionCol;
      _answerCol = prefs.getInt('answer_col') ?? AppConfig.defaultAnswerCol;
      _debugEnabled = prefs.getBool('debug_enabled') ?? false;

      if (_filePath != null && _filePath!.isNotEmpty) {
        await _loadColumns(_filePath!, reloadBank: true);
      } else {
        _statusText = '请先选择题库';
      }
    } catch (e) {
      _statusText = '初始化失败: $e';
    }

    if (mounted) setState(() => _isLoading = false);
  }

  Future<void> _browseFile() async {
    final result = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['xlsx', 'xls', 'csv'],
    );
    if (result == null || result.files.isEmpty) return;
    final path = result.files.single.path;
    if (path == null) return;

    setState(() {
      _filePath = path;
      _statusText = '正在读取题库...';
    });
    await _loadColumns(path);
  }

  Future<void> _loadColumns(String path, {bool reloadBank = false}) async {
    try {
      final headers = await QuestionBankService.getColumnHeaders(path);
      final preview = await QuestionBankService.previewData(path);

      if (_questionCol >= headers.length) _questionCol = 0;
      if (_answerCol >= headers.length) _answerCol = headers.length > 1 ? 1 : 0;

      if (reloadBank || _headers.isEmpty) {
        await _qbService.loadFromPath(path, questionCol: _questionCol, answerCol: _answerCol);
      }

      if (mounted) {
        setState(() {
          _headers = headers;
          _previewRows = preview;
          _statusText = '题库已加载 (${_qbService.questionCount} 题)';
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _headers = [];
          _previewRows = [];
          _statusText = '读取失败: $e';
        });
      }
    }
  }

  Future<void> _saveSettingsAndReload() async {
    if (_filePath == null || _filePath!.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('请先选择题库文件')),
      );
      return;
    }
    if (_headers.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('未能读取列信息')),
      );
      return;
    }
    if (_questionCol == _answerCol) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('题目列和答案列不能相同')),
      );
      return;
    }

    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('bank_path', _filePath!);
    await prefs.setInt('question_col', _questionCol);
    await prefs.setInt('answer_col', _answerCol);
    await prefs.setDouble('font_size', _fontSize);

    await _qbService.loadFromPath(_filePath!, questionCol: _questionCol, answerCol: _answerCol);
    if (mounted) {
      setState(() {
        _statusText = '题库已保存并加载 (${_qbService.questionCount} 题)';
      });
    }
  }

  Future<void> _toggleCapture() async {
    if (_isCapturing) {
      await _stopCapture();
    } else {
      await _startCapture();
    }
  }

  Future<void> _startCapture() async {
    try {
      _addLocalLog('I', 'Flutter', '_startCapture 开始');

      if (!_qbService.isLoaded) {
        _addLocalLog('W', 'Flutter', '题库未加载');
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('请先选择并保存题库文件')),
        );
        return;
      }

      _addLocalLog('I', 'Flutter', '检查悬浮窗权限...');
      final hasPermission = await _captureService.hasOverlayPermission();
      _addLocalLog('I', 'Flutter', '悬浮窗权限: $hasPermission');

      if (!hasPermission) {
        if (mounted) {
          final shouldRequest = await showDialog<bool>(
            context: context,
            builder: (ctx) => AlertDialog(
              backgroundColor: const Color(0xFF2d2d2d),
              title: const Text('需要悬浮窗权限', style: TextStyle(color: Colors.white)),
              content: const Text(
                '此功能需要显示在其他应用上层权限，授权后会出现识别框和答案悬浮框。',
                style: TextStyle(color: Colors.white70),
              ),
              actions: [
                TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('取消')),
                TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('去设置')),
              ],
            ),
          );
          if (shouldRequest == true) {
            await _captureService.requestOverlayPermission();
          }
        }
        return;
      }

      setState(() {
        _isCapturing = true;
        _statusText = '正在启动...';
        _currentQuestion = '';
        _matchResults = [];
        _lastText = null;
      });

      _addLocalLog('I', 'Flutter', '调用 startCapture...');
      final started = await _captureService.startCapture();
      _addLocalLog('I', 'Flutter', 'startCapture 返回: $started');

      if (!started) {
        _addLocalLog('E', 'Flutter', 'startCapture 返回 false');
        setState(() {
          _isCapturing = false;
          _statusText = '启动失败';
        });
        return;
      }

      setState(() => _statusText = '识别中...');
      _addLocalLog('I', 'Flutter', '更新结果悬浮框...');
      await _captureService.updateResultOverlay(status: '等待识别中...');

      _addLocalLog('I', 'Flutter', '监听捕获流...');
      _captureSubscription = _captureService.captureStream.listen(
        _onCaptureEvent,
        onError: (e) {
          _addLocalLog('E', 'Flutter', '捕获流错误: $e');
          setState(() => _statusText = '捕获错误: $e');
        },
      );
      _addLocalLog('I', 'Flutter', '_startCapture 完成');
    } catch (e, stack) {
      _addLocalLog('E', 'Flutter', '_startCapture 异常: $e\n$stack');
      setState(() {
        _isCapturing = false;
        _statusText = '启动异常: $e';
      });
    }
  }

  void _addLocalLog(String level, String tag, String msg) {
    // 同时显示在状态栏方便快速查看
    if (level == 'E') {
      debugPrint('[$level][$tag] $msg');
    }
  }

  Future<void> _stopCapture() async {
    await _captureSubscription?.cancel();
    _captureSubscription = null;
    await _captureService.stopCapture();
    setState(() {
      _isCapturing = false;
      _statusText = '已停止';
    });
  }

  Future<void> _onCaptureEvent(String imagePath) async {
    try {
      final text = await _ocrService.recognizeFromFile(imagePath);
      if (text.length < AppConfig.minOcrTextLength) {
        setState(() => _statusText = '未检测到文字');
        await _captureService.updateResultOverlay(status: '未检测到文字');
        return;
      }

      if (text == _lastText) return;
      _lastText = text;

      setState(() {
        _currentQuestion = text;
        _statusText = '匹配中...';
      });
      await _captureService.updateResultOverlay(recognizedText: text, status: '匹配中...');

      final results = _qbService.match(text);
      setState(() {
        _matchResults = results;
        if (results.isNotEmpty) {
          _statusText = '找到 ${results.length} 个匹配';
          Clipboard.setData(ClipboardData(text: results.first.answer));
        } else {
          _statusText = '未找到匹配题目';
        }
      });

      await _captureService.updateResultOverlay(
        recognizedText: text,
        answers: results.map((e) => e.answer).toList(),
        status: results.isNotEmpty ? '找到 ${results.length} 个匹配' : '未找到匹配题目',
      );
    } catch (e) {
      setState(() => _statusText = '识别错误: $e');
      await _captureService.updateResultOverlay(status: '识别错误: $e');
    }
  }

  @override
  void dispose() {
    _captureSubscription?.cancel();
    _ocrService.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('答题参考助手'),
        backgroundColor: const Color(0xFF1e1e1e),
      ),
      backgroundColor: const Color(0xFF1e1e1e),
      body: _isLoading
          ? Container(
              color: Colors.white,
              child: Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Image.asset(
                      'assets/icon.png',
                      width: 180,
                      height: 180,
                      errorBuilder: (_, __, ___) => const Icon(
                        Icons.quiz,
                        size: 150,
                        color: Color(0xFF0078D7),
                      ),
                    ),
                    const SizedBox(height: 24),
                    const Text(
                      '小星正在学习...',
                      style: TextStyle(
                        color: Colors.black38,
                        fontSize: 18,
                      ),
                    ),
                    const SizedBox(height: 24),
                    const SizedBox(
                      width: 24,
                      height: 24,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.black26,
                      ),
                    ),
                  ],
                ),
              ),
            )
          : Column(
              children: [
                _buildStatusBar(),
                Expanded(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _buildQuickSetupCard(),
                        const SizedBox(height: 16),
                        const Center(
                          child: Text(
                            '版权所有@七八个星天外',
                            style: TextStyle(
                              color: Colors.white38,
                              fontSize: 13,
                            ),
                          ),
                        ),
                        const SizedBox(height: 16),
                        if (_matchResults.isNotEmpty) ...[
                          const Text(
                            '最近匹配答案',
                            style: TextStyle(
                              color: Color(0xFFFFD700),
                              fontSize: 18,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          const SizedBox(height: 8),
                          ..._matchResults.map((r) => AnswerCard(
                                score: r.score,
                                question: r.question,
                                answer: r.answer,
                                fontSize: _fontSize,
                              )),
                        ],
                      ],
                    ),
                  ),
                ),
              ],
            ),
      bottomNavigationBar: _buildBottomBar(),
    );
  }

  Widget _buildQuickSetupCard() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: const Color(0xFF252525),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFF3a3a3a)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            '题库设置',
            style: TextStyle(
              color: Color(0xFFFFD700),
              fontSize: 18,
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: Text(
                  _filePath ?? '未选择文件',
                  style: TextStyle(
                    color: _filePath == null ? Colors.white38 : Colors.white70,
                    fontSize: 14,
                  ),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              const SizedBox(width: 8),
              ElevatedButton(onPressed: _browseFile, child: const Text('选择题库')),
            ],
          ),
          const SizedBox(height: 12),
          if (_headers.isNotEmpty) ...[
            Row(
              children: [
                Expanded(
                  child: _buildDropdown(
                    label: '题目列',
                    value: _questionCol,
                    onChanged: (v) => setState(() => _questionCol = v ?? 0),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: _buildDropdown(
                    label: '答案列',
                    value: _answerCol,
                    onChanged: (v) => setState(() => _answerCol = v ?? 0),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
          ],
          Row(
            children: [
              const Text('字号', style: TextStyle(color: Colors.white70)),
              Expanded(
                child: Slider(
                  value: _fontSize,
                  min: 12,
                  max: 72,
                  divisions: 30,
                  onChanged: (v) => setState(() => _fontSize = v),
                ),
              ),
              Text('${_fontSize.round()}px', style: const TextStyle(color: Colors.white70)),
            ],
          ),
          if (_previewRows.isNotEmpty && _headers.isNotEmpty) ...[
            const SizedBox(height: 8),
            _buildPreviewTable(),
          ],
          const SizedBox(height: 12),
          SizedBox(
            width: double.infinity,
            child: ElevatedButton(
              onPressed: _saveSettingsAndReload,
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF0078D7),
                foregroundColor: Colors.white,
              ),
              child: const Text('保存并加载题库'),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildDropdown({
    required String label,
    required int value,
    required ValueChanged<int?> onChanged,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: const TextStyle(color: Colors.white70, fontSize: 13)),
        const SizedBox(height: 4),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          decoration: BoxDecoration(
            color: const Color(0xFF2d2d2d),
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: const Color(0xFF444444)),
          ),
          child: DropdownButton<int>(
            value: value < _headers.length ? value : 0,
            isExpanded: true,
            dropdownColor: const Color(0xFF2d2d2d),
            style: const TextStyle(color: Colors.white),
            underline: const SizedBox(),
            items: List.generate(_headers.length, (i) {
              return DropdownMenuItem(value: i, child: Text(_headers[i], overflow: TextOverflow.ellipsis));
            }),
            onChanged: onChanged,
          ),
        ),
      ],
    );
  }

  Widget _buildPreviewTable() {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: DataTable(
        headingTextStyle: const TextStyle(color: Color(0xFFFFD700), fontWeight: FontWeight.bold),
        dataTextStyle: const TextStyle(color: Colors.white70, fontSize: 13),
        columns: [
          DataColumn(label: Text(_headers[_questionCol])),
          DataColumn(label: Text(_headers[_answerCol])),
        ],
        rows: _previewRows.take(3).map((row) {
          final q = _questionCol < row.length ? row[_questionCol] : '';
          final a = _answerCol < row.length ? row[_answerCol] : '';
          return DataRow(cells: [
            DataCell(Text(q.length > 24 ? '${q.substring(0, 24)}...' : q)),
            DataCell(Text(a.length > 24 ? '${a.substring(0, 24)}...' : a)),
          ]);
        }).toList(),
      ),
    );
  }

  Widget _buildStatusBar() {
    final Color statusColor;
    if (_isCapturing) {
      statusColor = const Color(0xFF4CAF50);
    } else if (_statusText.contains('失败') || _statusText.contains('错误')) {
      statusColor = const Color(0xFFF44336);
    } else {
      statusColor = Colors.white38;
    }

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      color: const Color(0xFF252525),
      child: Row(
        children: [
          if (_isCapturing)
            const SizedBox(
              width: 16,
              height: 16,
              child: CircularProgressIndicator(strokeWidth: 2, color: Color(0xFF4CAF50)),
            ),
          if (_isCapturing) const SizedBox(width: 8),
          Expanded(
            child: Text(
              _statusText,
              style: TextStyle(color: statusColor, fontSize: 14),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildBottomBar() {
    return Container(
      color: const Color(0xFF252525),
      child: SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (_debugEnabled) const DebugConsole(),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
              child: Row(
                children: [
                  const Icon(Icons.bug_report, size: 16, color: Colors.white38),
                  const SizedBox(width: 6),
                  const Text('调试模式', style: TextStyle(color: Colors.white38, fontSize: 13)),
                  const Spacer(),
                  Switch(
                    value: _debugEnabled,
                    activeColor: const Color(0xFF0078D7),
                    onChanged: (v) async {
                      setState(() => _debugEnabled = v);
                      final prefs = await SharedPreferences.getInstance();
                      await prefs.setBool('debug_enabled', v);
                    },
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: ElevatedButton.icon(
                onPressed: _toggleCapture,
                icon: Icon(_isCapturing ? Icons.stop : Icons.play_arrow),
                label: Text(_isCapturing ? '停止识别' : '开始识别'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: _isCapturing ? const Color(0xFFF44336) : const Color(0xFF4CAF50),
                  foregroundColor: Colors.white,
                  minimumSize: const Size(double.infinity, 52),
                  textStyle: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
