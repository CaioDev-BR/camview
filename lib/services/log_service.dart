import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

enum LogKind { info, alarm, error, download }

class LogEntry {
  LogEntry({
    required this.time,
    required this.kind,
    required this.message,
    this.camera,
  });

  final DateTime time;
  final LogKind kind;
  final String message;
  final String? camera;

  Map<String, dynamic> toJson() => {
        't': time.toIso8601String(),
        'k': kind.name,
        'm': message,
        if (camera != null) 'c': camera,
      };

  static LogEntry? fromJson(Map<String, dynamic> json) {
    final time = DateTime.tryParse('${json['t']}');
    LogKind? kind;
    for (final value in LogKind.values) {
      if (value.name == json['k']) {
        kind = value;
        break;
      }
    }
    if (time == null || kind == null) return null;
    return LogEntry(
      time: time,
      kind: kind,
      message: '${json['m']}',
      camera: json['c'] as String?,
    );
  }
}

/// Histórico de eventos do app (alarmes, erros, downloads), persistido em
/// `CamView/registro.jsonl`.
class LogService extends ChangeNotifier {
  LogService._();

  static final LogService instance = LogService._();

  static const _maxEntries = 500;

  final List<LogEntry> _entries = [];
  File? _file;

  Future<void> init() async {
    final docs = await getApplicationDocumentsDirectory();
    final dir = Directory(
      '${docs.path}${Platform.pathSeparator}CamView',
    );
    await dir.create(recursive: true);
    _file = File('${dir.path}${Platform.pathSeparator}registro.jsonl');
    final file = _file!;
    if (!await file.exists()) return;
    try {
      final lines = await file.readAsLines();
      for (final line in lines.skip(
        lines.length > _maxEntries ? lines.length - _maxEntries : 0,
      )) {
        if (line.trim().isEmpty) continue;
        final entry =
            LogEntry.fromJson(jsonDecode(line) as Map<String, dynamic>);
        if (entry != null) _entries.add(entry);
      }
    } catch (_) {
      // Registro corrompido: recomeça.
    }
    notifyListeners();
  }

  /// Mais recentes primeiro.
  List<LogEntry> get entries => List.unmodifiable(_entries.reversed);

  Future<void> add(LogKind kind, String message, {String? camera}) async {
    final entry = LogEntry(
      time: DateTime.now(),
      kind: kind,
      message: message,
      camera: camera,
    );
    _entries.add(entry);
    if (_entries.length > _maxEntries) _entries.removeAt(0);
    notifyListeners();
    try {
      await _file?.writeAsString(
        '${jsonEncode(entry.toJson())}\n',
        mode: FileMode.append,
      );
    } catch (_) {}
  }

  Future<void> clear() async {
    _entries.clear();
    notifyListeners();
    try {
      await _file?.writeAsString('');
    } catch (_) {}
  }
}
