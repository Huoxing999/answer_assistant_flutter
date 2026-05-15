import 'package:flutter/material.dart';
import 'package:file_picker/file_picker.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../config.dart';
import '../services/question_bank_service.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  String? _filePath;
  int _questionCol = AppConfig.defaultQuestionCol;
  int _answerCol = AppConfig.defaultAnswerCol;
  double _fontSize = AppConfig.defaultFontSize;
  List<String> _headers = [];
  List<List<String>> _previewRows = [];
  String _statusText = '';

  @override
  void initState() {
    super.initState();
    _loadSavedSettings();
  }

  Future<void> _loadSavedSettings() async {
    final prefs = await SharedPreferences.getInstance();
    setState(() {
      _filePath = prefs.getString('bank_path');
      _questionCol = prefs.getInt('question_col') ?? AppConfig.defaultQuestionCol;
      _answerCol = prefs.getInt('answer_col') ?? AppConfig.defaultAnswerCol;
      _fontSize = prefs.getDouble('font_size') ?? AppConfig.defaultFontSize;
    });
    if (_filePath != null) {
      _loadColumns(_filePath!);
    }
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
      _statusText = '正在读取文件...';
    });
    _loadColumns(path);
  }

  Future<void> _loadColumns(String path) async {
    try {
      final headers = await QuestionBankService.getColumnHeaders(path);
      final preview = await QuestionBankService.previewData(path);
      setState(() {
        _headers = headers;
        _previewRows = preview;
        _statusText = '已读取 ${headers.length} 列';
        // Reset column indices if out of range
        if (_questionCol >= headers.length) _questionCol = 0;
        if (_answerCol >= headers.length) _answerCol = headers.length > 1 ? 1 : 0;
      });
    } catch (e) {
      setState(() {
        _statusText = '读取失败: $e';
        _headers = [];
        _previewRows = [];
      });
    }
  }

  void _updatePreview() {
    // Trigger rebuild when column selection changes
    setState(() {});
  }

  Future<void> _onSave() async {
    if (_filePath == null || _filePath!.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('请先选择题库文件')),
      );
      return;
    }
    if (_headers.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('未能读取列信息，请重新选择文件')),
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

    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('设置已保存')),
      );
      Navigator.pop(context, true);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('题库设置'),
        backgroundColor: const Color(0xFF1e1e1e),
      ),
      backgroundColor: const Color(0xFF1e1e1e),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Step 1: File selection
            _sectionTitle('1. 选择题库文件'),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
                    decoration: BoxDecoration(
                      color: const Color(0xFF2d2d2d),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: const Color(0xFF444444)),
                    ),
                    child: Text(
                      _filePath ?? '未选择文件',
                      style: TextStyle(
                        color: _filePath != null ? Colors.white70 : Colors.white38,
                        fontSize: 14,
                      ),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                ElevatedButton(
                  onPressed: _browseFile,
                  child: const Text('浏览...'),
                ),
              ],
            ),
            if (_filePath != null && !_filePath!.endsWith('.xlsx') && !_filePath!.endsWith('.csv'))
              const Padding(
                padding: EdgeInsets.only(top: 4),
                child: Text(
                  '提示: 仅支持 .xlsx 和 .csv 格式，.xls 请先用 Excel 另存为 .xlsx',
                  style: TextStyle(color: Colors.orange, fontSize: 12),
                ),
              ),

            const SizedBox(height: 24),

            // Step 2: Column selection
            _sectionTitle('2. 选择列'),
            const SizedBox(height: 8),
            if (_statusText.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Text(_statusText, style: const TextStyle(color: Colors.white54, fontSize: 13)),
              ),
            if (_headers.isNotEmpty) ...[
              Row(
                children: [
                  Expanded(
                    child: _columnDropdown(
                      label: '题目列',
                      value: _questionCol,
                      onChanged: (v) {
                        if (v != null) setState(() => _questionCol = v);
                        _updatePreview();
                      },
                    ),
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: _columnDropdown(
                      label: '答案列',
                      value: _answerCol,
                      onChanged: (v) {
                        if (v != null) setState(() => _answerCol = v);
                        _updatePreview();
                      },
                    ),
                  ),
                ],
              ),
            ],

            const SizedBox(height: 24),

            // Step 3: Preview
            if (_previewRows.isNotEmpty && _headers.isNotEmpty) ...[
              _sectionTitle('3. 数据预览'),
              const SizedBox(height: 8),
              _buildPreviewTable(),
              const SizedBox(height: 24),
            ],

            // Font size
            _sectionTitle('字体大小'),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: Slider(
                    value: _fontSize,
                    min: 12,
                    max: 72,
                    divisions: 30,
                    label: '${_fontSize.round()} px',
                    onChanged: (v) => setState(() => _fontSize = v),
                  ),
                ),
                SizedBox(
                  width: 60,
                  child: Text(
                    '${_fontSize.round()} px',
                    style: const TextStyle(color: Colors.white70),
                    textAlign: TextAlign.center,
                  ),
                ),
              ],
            ),

            const SizedBox(height: 32),

            // Save button
            SizedBox(
              width: double.infinity,
              height: 48,
              child: ElevatedButton(
                onPressed: _onSave,
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF0078D7),
                  foregroundColor: Colors.white,
                ),
                child: const Text('保存设置', style: TextStyle(fontSize: 16)),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _sectionTitle(String text) {
    return Text(
      text,
      style: const TextStyle(
        color: Color(0xFFFFD700),
        fontSize: 16,
        fontWeight: FontWeight.bold,
      ),
    );
  }

  Widget _columnDropdown({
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
              return DropdownMenuItem(
                value: i,
                child: Text(_headers[i], overflow: TextOverflow.ellipsis),
              );
            }),
            onChanged: onChanged,
          ),
        ),
      ],
    );
  }

  Widget _buildPreviewTable() {
    return Container(
      decoration: BoxDecoration(
        color: const Color(0xFF2d2d2d),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: const Color(0xFF444444)),
      ),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: DataTable(
          headingTextStyle: const TextStyle(color: Color(0xFFFFD700), fontWeight: FontWeight.bold),
          dataTextStyle: const TextStyle(color: Colors.white70, fontSize: 13),
          columns: [
            DataColumn(label: Text(_headers.isNotEmpty && _questionCol < _headers.length
                ? _headers[_questionCol]
                : '题目')),
            DataColumn(label: Text(_headers.isNotEmpty && _answerCol < _headers.length
                ? _headers[_answerCol]
                : '答案')),
          ],
          rows: _previewRows.map((row) {
            final q = _questionCol < row.length ? row[_questionCol] : '';
            final a = _answerCol < row.length ? row[_answerCol] : '';
            return DataRow(cells: [
              DataCell(Text(q.length > 40 ? '${q.substring(0, 40)}...' : q)),
              DataCell(Text(a.length > 40 ? '${a.substring(0, 40)}...' : a)),
            ]);
          }).toList(),
        ),
      ),
    );
  }
}
