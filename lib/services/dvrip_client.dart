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

  final BytesBuilder _buffer = BytesBuilder(copy: true);
  final List<Completer<Map<String, dynamic>?>> _pending = [];
  final StreamController<Map<String, dynamic>> _alarms =
      StreamController.broadcast();
  Future<void> _queue = Future<void>.value();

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
      _pending.add(completer);
      try {
        _writePacket(socket, msg, data);
      } catch (_) {
        _pending.remove(completer);
        completer.complete(null);
        return completer.future;
      }
      try {
        return await completer.future.timeout(timeout);
      } on TimeoutException {
        _pending.remove(completer);
        return null;
      }
    });
  }

  void _writePacket(Socket socket, int msg, Map<String, dynamic> data) {
    final payload = utf8.encode(jsonEncode(data));
    final header = ByteData(20);
    header.setUint8(0, 0xFF);
    header.setUint8(1, 0);
    header.setUint32(4, _session, Endian.little);
    header.setUint32(8, _sequence++, Endian.little);
    header.setUint16(14, msg, Endian.little);
    header.setUint32(16, payload.length + 2, Endian.little);
    socket.add(header.buffer.asUint8List());
    socket.add(payload);
    socket.add(const [0x0A, 0x00]);
  }

  void _onData(Uint8List chunk) {
    _buffer.add(chunk);
    while (true) {
      final bytes = _buffer.toBytes();
      if (bytes.length < 20) return;
      if (bytes[0] != 0xFF) {
        final next = bytes.indexOf(0xFF, 1);
        _buffer.clear();
        if (next >= 0) _buffer.add(bytes.sublist(next));
        continue;
      }
      final header = ByteData.sublistView(bytes, 0, 20);
      final session = header.getUint32(4, Endian.little);
      final msg = header.getUint16(14, Endian.little);
      final length = header.getUint32(16, Endian.little);
      if (length > 32 * 1024 * 1024) {
        _buffer.clear();
        return;
      }
      if (bytes.length < 20 + length) return;
      final payload = bytes.sublist(20, 20 + length);
      final rest = bytes.sublist(20 + length);
      _buffer.clear();
      _buffer.add(rest);
      _handlePacket(session, msg, payload);
    }
  }

  void _handlePacket(int session, int msg, Uint8List payload) {
    if (session != 0) _lastHeaderSession = session;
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
      _pending.removeAt(0).complete(json);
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
    while (_pending.isNotEmpty) {
      _pending.removeAt(0).complete(null);
    }
  }

  void close() {
    _disposed = true;
    _keepAliveTimer?.cancel();
    _keepAliveTimer = null;
    try {
      _socket?.destroy();
    } catch (_) {}
    _socket = null;
    while (_pending.isNotEmpty) {
      _pending.removeAt(0).complete(null);
    }
    _alarms.close();
  }
}
