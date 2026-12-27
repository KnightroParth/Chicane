import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

enum LogLevel { info, warn, error }

class LogEntry {
  LogEntry({
    required this.timestamp,
    required this.level,
    required this.source,
    required this.message,
  });

  final DateTime timestamp;
  final LogLevel level;
  final String source;
  final String message;

  String format() {
    final ts = timestamp.toIso8601String();
    final tag = level.name.toUpperCase().padRight(5);
    return '[$ts] $tag [$source] $message';
  }
}

/// Lightweight in-memory + rotating file logger for field crashes and diagnostics.
class AppLogger extends ChangeNotifier {
  AppLogger._();

  static final AppLogger instance = AppLogger._();
  static const int _maxEntries = 500;
  static const int _maxFileBytes = 256 * 1024;

  final List<LogEntry> _entries = [];
  File? _logFile;
  bool _initialized = false;

  List<LogEntry> get entries => List.unmodifiable(_entries);

  Future<void> init() async {
    if (_initialized) return;
    _initialized = true;
    try {
      final dir = await getApplicationDocumentsDirectory();
      final file = File('${dir.path}/chicane.log');
      _logFile = file;
      if (await file.exists()) {
        final len = await file.length();
        if (len > _maxFileBytes) {
          await file.writeAsString('', flush: true);
        }
      }
      info('app', 'Logger initialized (android)');
    } catch (_) {
      // Keep running with in-memory buffer only if filesystem is unavailable.
    }
  }

  void info(String source, String message) {
    _add(LogLevel.info, source, message);
  }

  void warn(String source, String message) {
    _add(LogLevel.warn, source, message);
  }

  void error(String source, Object err, [StackTrace? stack]) {
    final details = stack == null ? '$err' : '$err\n$stack';
    _add(LogLevel.error, source, details);
  }

  void _add(LogLevel level, String source, String message) {
    final entry = LogEntry(
      timestamp: DateTime.now(),
      level: level,
      source: source,
      message: message,
    );
    _entries.insert(0, entry);
    if (_entries.length > _maxEntries) {
      _entries.removeLast();
    }
    notifyListeners();
    _appendToFile(entry);
  }

  void _appendToFile(LogEntry entry) {
    final file = _logFile;
    if (file == null) return;
    unawaited(
      file.writeAsString('${entry.format()}\n', mode: FileMode.append).catchError((_) => file),
    );
  }

  void clear() {
    _entries.clear();
    notifyListeners();
    final file = _logFile;
    if (file != null) {
      unawaited(file.writeAsString('', flush: true).catchError((_) => file));
    }
  }

  String exportText() {
    final buffer = StringBuffer();
    buffer.writeln('Chicane Diagnostic Log');
    buffer.writeln('Version: 0.1.0+1');
    buffer.writeln('Platform: ${defaultTargetPlatform.name}');
    buffer.writeln('Entries: ${_entries.length}');
    buffer.writeln('---');
    for (final entry in _entries.reversed) {
      buffer.writeln(entry.format());
    }
    return buffer.toString();
  }

  Future<void> shareLogs() async {
    final text = exportText();
    await SharePlus.instance.share(
      ShareParams(
        text: text,
        title: 'Chicane Logs',
      ),
    );
  }
}
