import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../services/capture_bridge_service.dart';

class DebugConsole extends StatefulWidget {
  const DebugConsole({super.key});

  @override
  State<DebugConsole> createState() => _DebugConsoleState();
}

class _DebugConsoleState extends State<DebugConsole> {
  final List<LogEntry> _logs = [];
  final _captureService = CaptureBridgeService();
  StreamSubscription? _logSubscription;
  final _scrollController = ScrollController();
  bool _expanded = false;
  String? _crashLog;
  bool _crashLoaded = false;

  @override
  void initState() {
    super.initState();
    _loadCrashLog();
    _logSubscription = _captureService.logStream.listen((entry) {
      if (!mounted) return;
      setState(() {
        _logs.add(entry);
        if (_logs.length > 500) _logs.removeAt(0);
      });
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_scrollController.hasClients) {
          _scrollController.jumpTo(_scrollController.position.maxScrollExtent);
        }
      });
    }, onError: (e) {
      if (!mounted) return;
      setState(() {
        _logs.add(LogEntry(level: 'E', tag: 'Flutter', message: '日志流错误: $e'));
      });
    });
  }

  Future<void> _loadCrashLog() async {
    try {
      final crashLog = await _captureService.getCrashLog();
      if (!mounted) return;
      if (crashLog.trim().isNotEmpty) {
        setState(() {
          _crashLog = crashLog;
          _crashLoaded = true;
          _expanded = true;
        });
      } else {
        setState(() => _crashLoaded = true);
      }
    } catch (e) {
      if (mounted) setState(() => _crashLoaded = true);
    }
  }

  @override
  void dispose() {
    _logSubscription?.cancel();
    _scrollController.dispose();
    super.dispose();
  }

  void _copyAllLogs() {
    final buffer = StringBuffer();
    if (_crashLog != null && _crashLog!.trim().isNotEmpty) {
      buffer.writeln('=== 上次崩溃日志 ===');
      buffer.writeln(_crashLog);
      buffer.writeln();
    }
    if (_logs.isNotEmpty) {
      buffer.writeln('=== 实时日志 ===');
      for (final log in _logs) {
        buffer.writeln('${log.timeStr} [${log.level}] ${log.tag}: ${log.message}');
      }
    }
    final text = buffer.toString().trim();
    if (text.isEmpty) return;
    Clipboard.setData(ClipboardData(text: text));
  }

  Color _levelColor(String level) {
    switch (level) {
      case 'E':
        return const Color(0xFFF44336);
      case 'W':
        return const Color(0xFFFF9800);
      case 'I':
        return const Color(0xFF4CAF50);
      case 'D':
        return const Color(0xFF90CAF9);
      default:
        return Colors.white54;
    }
  }

  @override
  Widget build(BuildContext context) {
    final hasCrash = _crashLog != null && _crashLog!.trim().isNotEmpty;
    final errorCount = _logs.where((l) => l.level == 'E').length;

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        GestureDetector(
          onTap: () => setState(() => _expanded = !_expanded),
          child: Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              color: hasCrash ? const Color(0xFF2a1010) : const Color(0xFF1a1a2e),
              border: Border(
                top: BorderSide(
                  color: hasCrash ? const Color(0xFFF44336).withOpacity(0.3) : Colors.white.withOpacity(0.1),
                ),
              ),
            ),
            child: Row(
              children: [
                Icon(
                  hasCrash ? Icons.error_outline : Icons.terminal,
                  size: 16,
                  color: hasCrash ? const Color(0xFFF44336) : Colors.white.withOpacity(0.6),
                ),
                const SizedBox(width: 8),
                Text(
                  hasCrash ? '上次崩溃日志 (点击查看)' : '调试控制台 (${_logs.length})',
                  style: TextStyle(
                    color: hasCrash ? const Color(0xFFF44336) : Colors.white.withOpacity(0.6),
                    fontSize: 13,
                    fontWeight: hasCrash ? FontWeight.bold : FontWeight.normal,
                  ),
                ),
                const Spacer(),
                if (errorCount > 0)
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                    decoration: BoxDecoration(
                      color: const Color(0xFFF44336),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      '$errorCount',
                      style: const TextStyle(color: Colors.white, fontSize: 11),
                    ),
                  ),
                const SizedBox(width: 8),
                Icon(
                  _expanded ? Icons.expand_more : Icons.expand_less,
                  size: 20,
                  color: hasCrash ? const Color(0xFFF44336) : Colors.white.withOpacity(0.6),
                ),
              ],
            ),
          ),
        ),
        if (_expanded)
          Container(
            height: 280,
            color: const Color(0xFF0d1117),
            child: Column(
              children: [
                Expanded(
                  child: hasCrash
                      ? SingleChildScrollView(
                          padding: const EdgeInsets.all(10),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  const Icon(Icons.warning, color: Color(0xFFF44336), size: 16),
                                  const SizedBox(width: 6),
                                  const Text(
                                    '上次崩溃日志:',
                                    style: TextStyle(
                                      color: Color(0xFFF44336),
                                      fontWeight: FontWeight.bold,
                                      fontSize: 13,
                                    ),
                                  ),
                                  const Spacer(),
                                  GestureDetector(
                                    onTap: () {
                                      setState(() => _crashLog = null);
                                      _captureService.clearCrashLog();
                                    },
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                      decoration: BoxDecoration(
                                        color: Colors.white.withOpacity(0.1),
                                        borderRadius: BorderRadius.circular(4),
                                      ),
                                      child: const Text('关闭', style: TextStyle(color: Colors.white60, fontSize: 12)),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 8),
                              Container(
                                width: double.infinity,
                                padding: const EdgeInsets.all(10),
                                decoration: BoxDecoration(
                                  color: const Color(0xFF1a0a0a),
                                  borderRadius: BorderRadius.circular(6),
                                  border: Border.all(color: const Color(0xFFF44336).withOpacity(0.3)),
                                ),
                                child: SelectableText(
                                  _crashLog!,
                                  style: const TextStyle(
                                    fontFamily: 'monospace',
                                    fontSize: 12,
                                    color: Color(0xFFFFB4AB),
                                    height: 1.5,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        )
                      : _logs.isEmpty
                          ? Center(
                              child: Text(
                                _crashLoaded ? '等待日志...' : '加载中...',
                                style: TextStyle(color: Colors.white.withOpacity(0.3)),
                              ),
                            )
                          : ListView.builder(
                              controller: _scrollController,
                              itemCount: _logs.length,
                              itemBuilder: (ctx, i) {
                                final log = _logs[i];
                                return Padding(
                                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 1),
                                  child: RichText(
                                    text: TextSpan(
                                      style: const TextStyle(
                                        fontFamily: 'monospace',
                                        fontSize: 11,
                                        height: 1.4,
                                      ),
                                      children: [
                                        TextSpan(
                                          text: '${log.timeStr} ',
                                          style: TextStyle(color: Colors.white.withOpacity(0.3)),
                                        ),
                                        TextSpan(
                                          text: '[${log.level}] ',
                                          style: TextStyle(
                                            color: _levelColor(log.level),
                                            fontWeight: FontWeight.bold,
                                          ),
                                        ),
                                        TextSpan(
                                          text: '${log.tag}: ',
                                          style: TextStyle(color: Colors.white.withOpacity(0.5)),
                                        ),
                                        TextSpan(
                                          text: log.message,
                                          style: TextStyle(
                                            color: log.level == 'E'
                                                ? const Color(0xFFFFB4AB)
                                                : Colors.white.withOpacity(0.8),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                );
                              },
                            ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  decoration: BoxDecoration(
                    border: Border(top: BorderSide(color: Colors.white.withOpacity(0.05))),
                  ),
                  child: Row(
                    children: [
                      Text(
                        '${_logs.length} 条',
                        style: TextStyle(color: Colors.white.withOpacity(0.3), fontSize: 11),
                      ),
                      const Spacer(),
                      GestureDetector(
                        onTap: _copyAllLogs,
                        child: Icon(
                          Icons.copy,
                          size: 18,
                          color: Colors.white.withOpacity(0.4),
                        ),
                      ),
                      const SizedBox(width: 12),
                      GestureDetector(
                        onTap: () => setState(() => _logs.clear()),
                        child: Icon(
                          Icons.delete_outline,
                          size: 18,
                          color: Colors.white.withOpacity(0.4),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}
