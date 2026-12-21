import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'sofia_hash.dart';

/// Cliente do protocolo DVRIP ("Sofia") das câmeras Xiongmai/iCSee.
///
/// Fala o suficiente para: login, keepalive, PTZ, leitura/escrita de
/// configurações e recebimento de alarmes (motion detection etc).
class DvripClient {
  DvripClient({
    required this.host,
    required this.port,
    required this.username,
    required this.password,
  });

  final String host;
  final int port;
  final String username;
  final String password;

  Socket? _socket;
  int _session = 0;
  int _sequence = 0;
  int _aliveInterval = 20;
  int _lastHeaderSession = 0;
  Timer? _keepAliveTimer;
  bool _disposed = false;

  Uint8List _receiveBuffer = Uint8List(0);
  int _receiveOffset = 0;
  final Map<int, Completer<Map<String, dynamic>?>> _pending = {};
  final StreamController<Map<String, dynamic>> _alarms =
      StreamController.broadcast();
  Future<void> _queue = Future<void>.value();

  IOSink? _downloadSink;
  Completer<void>? _downloadDone;
  Completer<void>? _downloadClosed;
  Timer? _downloadWatchdog;
  Duration _downloadInactivity = const Duration(seconds: 30);
  void Function(int bytes)? _downloadProgress;
  int _downloadedBytes = 0;

  /// Eventos de alarme enviados pela câmera (movimento, perda de vídeo...).
  Stream<Map<String, dynamic>> get alarms => _alarms.stream;

  bool get isConnected => _socket != null;

  String get sessionHex =>
      '0x${_session.toRadixString(16).padLeft(8, '0').toUpperCase()}';

  Future<void> connect() async {
    if (_socket != null) return;
    final socket = await Socket.connect(
      host,
      port,
      timeout: const Duration(seconds: 6),
    );
    socket.setOption(SocketOption.tcpNoDelay, true);
    _socket = socket;
    socket.listen(
      _onData,
      onError: (_) => _onSocketClosed(),
      onDone: _onSocketClosed,
      cancelOnError: true,
    );
  }

  Future<bool> login() async {
    await connect();
    final reply = await _request(1000, {
      'EncryptType': 'MD5',
      'LoginType': 'DVRIP-Web',
      'PassWord': sofiaHash(password),
      'UserName': username,
    });
    if (reply == null) return false;
    final ret = reply['Ret'];
    if (ret != 100 && ret != 150) return false;
    final sessionId = reply['SessionID'];
    if (sessionId is String) {
      _session = int.tryParse(sessionId, radix: 16) ?? _lastHeaderSession;
    } else {
      _session = _lastHeaderSession;
    }
    _aliveInterval = (reply['AliveInterval'] as num?)?.toInt() ?? 20;
    _startKeepAlive();
    return true;
  }

  /// Assina os eventos de alarme da câmera (movimento, etc).
  Future<bool> subscribeAlarms() async {
    final reply = await _request(1500, {'Name': '', 'SessionID': sessionHex});
    return (reply?['Ret'] as int?) == 100;
  }

  /// Movimento PTZ. Para mover e parar, envie o mesmo comando com
  /// [preset] 65535 (iniciar) e -1 (parar).
  Future<bool> ptz(
    String command, {
    int step = 5,
    int preset = -1,
    int channel = 0,
  }) async {
    final reply = await _request(1400, {
      'Name': 'OPPTZControl',
      'SessionID': sessionHex,
      'OPPTZControl': {
        'Command': command,
        'Parameter': {
          'AUX': {'Number': 0, 'Status': 'On'},
          'Channel': channel,
          'MenuOpts': 'Enter',
          'Pattern': 'Start',
          'Preset': preset,
          'Step': step,
          'Tour': 0,
        },
      },
    });
    return (reply?['Ret'] as int?) == 100;
  }

  /// Leitura genérica de configuração (ex.: "Detect", "Simplify.Encode").
  Future<Map<String, dynamic>?> getInfo(String name, {int code = 1042}) {
    return _request(code, {'Name': name, 'SessionID': sessionHex});
  }

  /// Escrita genérica de configuração.
  Future<Map<String, dynamic>?> setInfo(
    String name,
    Map<String, dynamic> value, {
    int code = 1040,
  }) {
    return _request(code, {
      'Name': name,
      'SessionID': sessionHex,
      name: value,
    });
  }

  Future<Map<String, dynamic>?> _request(
    int msg,
    Map<String, dynamic> data, {
    Duration timeout = const Duration(seconds: 8),
  }) {
    final completer = Completer<Map<String, dynamic>?>();
    final previous = _queue;
    _queue = completer.future.then((_) {}, onError: (_) {});
    return previous.then((_) async {
      final socket = _socket;
      if (socket == null) {
        completer.complete(null);
        return completer.future;
      }
      final sequence = _writePacket(socket, msg, data);
      _pending[sequence] = completer;
      try {
        return await completer.future.timeout(timeout);
      } on TimeoutException {
        _pending.remove(sequence);
        return null;
      }
    });
  }

  int _writePacket(Socket socket, int msg, Map<String, dynamic> data) {
    final payload = utf8.encode(jsonEncode(data));
    final sequence = _sequence++;
    final header = ByteData(20);
    header.setUint8(0, 0xFF);
    header.setUint8(1, 0);
    header.setUint32(4, _session, Endian.little);
    header.setUint32(8, sequence, Endian.little);
    header.setUint16(14, msg, Endian.little);
    header.setUint32(16, payload.length + 2, Endian.little);
    socket.add(header.buffer.asUint8List());
    socket.add(payload);
    socket.add(const [0x0A, 0x00]);
    return sequence;
  }

  void _onData(Uint8List chunk) {
    final remaining = _receiveBuffer.length - _receiveOffset;
    if (remaining <= 0) {
      _receiveBuffer = chunk;
      _receiveOffset = 0;
    } else {
      final merged = Uint8List(remaining + chunk.length);
      merged.setAll(0, Uint8List.sublistView(
        _receiveBuffer,
        _receiveOffset,
      ));
      merged.setAll(remaining, chunk);
      _receiveBuffer = merged;
      _receiveOffset = 0;
    }

    while (true) {
      final available = _receiveBuffer.length - _receiveOffset;
      if (available < 20) return;
      if (_receiveBuffer[_receiveOffset] != 0xFF) {
        final next = _receiveBuffer.indexOf(0xFF, _receiveOffset + 1);
        if (next < 0) {
          _receiveOffset = _receiveBuffer.length;
          return;
        }
        _receiveOffset = next;
        continue;
      }
      final header = ByteData.sublistView(
        _receiveBuffer,
        _receiveOffset,
        _receiveOffset + 20,
      );
      final session = header.getUint32(4, Endian.little);
      final sequence = header.getUint32(8, Endian.little);
      final msg = header.getUint16(14, Endian.little);
      final length = header.getUint32(16, Endian.little);
      if (length > 32 * 1024 * 1024) {
        _receiveOffset = _receiveBuffer.length;
        return;
      }
      if (available < 20 + length) return;
      final payload = Uint8List.sublistView(
        _receiveBuffer,
        _receiveOffset + 20,
        _receiveOffset + 20 + length,
      );
      _receiveOffset += 20 + length;
      _handlePacket(session, sequence, msg, payload);
    }
  }

  void _handlePacket(
    int session,
    int sequence,
    int msg,
    Uint8List payload,
  ) {
    if (session != 0) _lastHeaderSession = session;

    // Durante um download do cartão SD, pacotes binários são gravados no
    // arquivo; JSON continua sendo processado normalmente (keepalive etc).
    if (_downloadSink != null) {
      if (payload.isEmpty) {
        _finishDownload();
        return;
      }
      if (!_looksLikeJson(payload)) {
        _downloadSink!.add(payload);
        _downloadedBytes += payload.length;
        _downloadProgress?.call(_downloadedBytes);
        _resetDownloadWatchdog();
        return;
      }
    }

    var body = payload;
    if (body.length >= 2 &&
        body[body.length - 2] == 0x0A &&
        body[body.length - 1] == 0x00) {
      body = body.sublist(0, body.length - 2);
    }
    Map<String, dynamic>? json;
    try {
      final decoded = jsonDecode(utf8.decode(body, allowMalformed: true));
      if (decoded is Map<String, dynamic>) json = decoded;
    } catch (_) {
      // Pacote binário (snapshot, mídia): ignorado neste canal.
    }
    if (json == null) return;

    final isAlarm = msg == 1504 ||
        msg == 1506 ||
        json['Name'] == 'AlarmInfo' ||
        json.containsKey('AlarmInfo');
    if (isAlarm) {
      if (!_alarms.isClosed) _alarms.add(json);
      return;
    }
    if (_pending.isNotEmpty) {
      final completer = _pending.remove(sequence);
      if (completer != null) {
        completer.complete(json);
      } else if (sequence == 0) {
        // Câmera que não ecoa a sequência: cai no pareamento por ordem.
        final key = _pending.keys.first;
        _pending.remove(key)?.complete(json);
      }
      // Resposta atrasada de requisição já expirada: descarta.
    }
  }

  void _startKeepAlive() {
    _keepAliveTimer?.cancel();
    final seconds = _aliveInterval > 10
        ? _aliveInterval - 5
        : (_aliveInterval ~/ 2).clamp(5, 60);
    _keepAliveTimer = Timer.periodic(Duration(seconds: seconds), (_) {
      _request(1006, {'Name': 'KeepAlive', 'SessionID': sessionHex},
              timeout: const Duration(seconds: 6))
          .then((reply) {
        if (reply == null && !_disposed) _onSocketClosed();
      });
    });
  }

  void _onSocketClosed() {
    _keepAliveTimer?.cancel();
    _keepAliveTimer = null;
    try {
      _socket?.destroy();
    } catch (_) {}
    _socket = null;
    for (final completer in _pending.values) {
      if (!completer.isCompleted) completer.complete(null);
    }
    _pending.clear();
  }

  /// Lista arquivos do cartão SD entre [begin] e [end].
  ///
  /// [type] é `h264` para gravações e `jpg` para fotos.
  Future<List<Map<String, dynamic>>> queryFiles({
    required DateTime begin,
    required DateTime end,
    String type = 'h264',
    int channel = 0,
  }) async {
    // A câmera devolve no máximo 64 arquivos por resposta: repete a consulta
    // avançando o início até esgotar (limite de 512 para não travar).
    final found = <String, Map<String, dynamic>>{};
    var cursor = begin;
    for (var page = 0; page < 8; page++) {
      final reply = await _request(1440, {
        'Name': 'OPFileQuery',
        'SessionID': sessionHex,
        'OPFileQuery': {
          'BeginTime': _formatTime(cursor),
          'Channel': channel,
          'DriverTypeMask': '0x0000FFFF',
          'EndTime': _formatTime(end),
          'Event': '*',
          'StreamType': '0x00000000',
          'Type': type,
        },
      });
      if (reply == null || reply['Ret'] != 100) break;
      final list = reply['OPFileQuery'];
      if (list is! List) break;
      final items = list.whereType<Map<String, dynamic>>().toList();
      for (final item in items) {
        final name = item['FileName'];
        if (name is String) found[name] = item;
      }
      if (items.length < 64) break;
      final last = DateTime.tryParse('${items.last['BeginTime']}');
      if (last == null) break;
      cursor = last.add(const Duration(seconds: 1));
      if (cursor.isAfter(end)) break;
    }
    final result = found.values.toList()
      ..sort((a, b) => '${a['BeginTime']}'.compareTo('${b['BeginTime']}'));
    return result;
  }

  /// Baixa um arquivo do cartão SD da câmera para [targetPath].
  ///
  /// [fileName], [begin] e [end] vêm de [queryFiles].
  Future<void> downloadFile({
    required String fileName,
    required DateTime begin,
    required DateTime end,
    required String targetPath,
    void Function(int bytes)? onProgress,
    int streamType = 0,
    Duration inactivityTimeout = const Duration(seconds: 30),
  }) async {
    // Um download anterior pode estar se encerrando: pede para parar e
    // espera a limpeza (com limite, para nunca travar o próximo).
    final closing = _downloadClosed;
    if (closing != null && !closing.isCompleted) {
      cancelDownload();
      await closing.future.timeout(
        const Duration(seconds: 3),
        onTimeout: () {},
      );
    }
    final socket = _socket;
    if (socket == null) throw StateError('Não conectado à câmera');

    final file = File(targetPath);
    await file.parent.create(recursive: true);
    final sink = file.openWrite();
    final done = Completer<void>();
    final closed = _downloadClosed = Completer<void>();
    _downloadSink = sink;
    _downloadDone = done;
    _downloadProgress = onProgress;
    _downloadedBytes = 0;
    _downloadInactivity = inactivityTimeout;
    _resetDownloadWatchdog();

    final parameters = {
      'PlayMode': 'ByName',
      'FileName': fileName,
      'StreamType': streamType,
      'Value': 0,
      'TransMode': 'TCP',
    };
    final beginText = _formatTime(begin);
    final endText = _formatTime(end);

    try {
      var claim = await _request(1424, {
        'Name': 'OPPlayBack',
        'SessionID': sessionHex,
        'OPPlayBack': {
          'Action': 'Claim',
          'Parameter': parameters,
          'StartTime': beginText,
          'EndTime': endText,
        },
      });
      if (claim == null || claim['Ret'] != 100) {
        // Limpa um playback que tenha ficado preso na câmera e tenta de novo.
        _writePacket(socket, 1420, {
          'Name': 'OPPlayBack',
          'SessionID': sessionHex,
          'OPPlayBack': {
            'Action': 'DownloadStop',
            'Parameter': parameters,
            'StartTime': beginText,
            'EndTime': endText,
          },
        });
        await Future<void>.delayed(const Duration(seconds: 1));
        claim = await _request(1424, {
          'Name': 'OPPlayBack',
          'SessionID': sessionHex,
          'OPPlayBack': {
            'Action': 'Claim',
            'Parameter': parameters,
            'StartTime': beginText,
            'EndTime': endText,
          },
        });
      }
      if (claim == null || claim['Ret'] != 100) {
        throw StateError(
          'A câmera não autorizou o download '
          '(Ret: ${claim?['Ret'] ?? 'sem resposta'})',
        );
      }
      _writePacket(socket, 1420, {
        'Name': 'OPPlayBack',
        'SessionID': sessionHex,
        'OPPlayBack': {
          'Action': 'DownloadStart',
          'Parameter': parameters,
          'StartTime': beginText,
          'EndTime': endText,
        },
      });
      await done.future;
    } finally {
      _downloadSink = null;
      _downloadDone = null;
      _downloadProgress = null;
      _downloadWatchdog?.cancel();
      _downloadWatchdog = null;
      // Libera o próximo download antes de qualquer await que possa travar.
      if (identical(_downloadClosed, closed)) _downloadClosed = null;
      if (!closed.isCompleted) closed.complete();
      try {
        await sink.close();
      } catch (_) {}
      if (_socket != null) {
        try {
          _writePacket(_socket!, 1420, {
            'Name': 'OPPlayBack',
            'SessionID': sessionHex,
            'OPPlayBack': {
              'Action': 'DownloadStop',
              'Parameter': {
                'FileName': fileName,
                'PlayMode': 'ByName',
                'StreamType': 0,
                'TransMode': 'TCP',
                'Channel': 0,
                'Value': 0,
              },
              'StartTime': beginText,
              'EndTime': endText,
            },
          });
        } catch (_) {}
      }
    }
  }

  /// Interrompe o download em andamento (se houver).
  void cancelDownload() {
    final done = _downloadDone;
    if (done != null && !done.isCompleted) {
      done.completeError(StateError('Download cancelado'));
    }
  }

  static bool _looksLikeJson(Uint8List payload) {
    for (final byte in payload) {
      if (byte == 0x20 || byte == 0x0A || byte == 0x0D || byte == 0x09) {
        continue;
      }
      return byte == 0x7B; // '{'
    }
    return false;
  }

  void _resetDownloadWatchdog() {
    _downloadWatchdog?.cancel();
    _downloadWatchdog = Timer(_downloadInactivity, () {
      final done = _downloadDone;
      if (done != null && !done.isCompleted) {
        done.completeError(
          TimeoutException('Download parou de receber dados'),
        );
      }
    });
  }

  void _finishDownload() {
    _downloadWatchdog?.cancel();
    final done = _downloadDone;
    if (done != null && !done.isCompleted) done.complete();
  }

  static String _formatTime(DateTime time) {
    String two(int v) => v.toString().padLeft(2, '0');
    return '${time.year}-${two(time.month)}-${two(time.day)} '
        '${two(time.hour)}:${two(time.minute)}:${two(time.second)}';
  }

  void close() {
    _disposed = true;
    _keepAliveTimer?.cancel();
    _keepAliveTimer = null;
    _downloadWatchdog?.cancel();
    final download = _downloadDone;
    if (download != null && !download.isCompleted) {
      download.completeError(StateError('Conexão encerrada'));
    }
    try {
      _socket?.destroy();
    } catch (_) {}
    _socket = null;
    for (final completer in _pending.values) {
      if (!completer.isCompleted) completer.complete(null);
    }
    _pending.clear();
    _alarms.close();
  }
}
