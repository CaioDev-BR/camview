import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path_provider/path_provider.dart';

class UpdateInfo {
  const UpdateInfo({
    required this.version,
    required this.assetId,
    required this.notes,
  });

  final String version;
  final int assetId;
  final String notes;
}

class UpdateException implements Exception {
  const UpdateException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Verifica, baixa e instala novas versões do APK direto pelo app.
class UpdateService {
  static const _repo = 'CaioDev-BR/camview';
  static const _channel = MethodChannel('camview/install');

  static Future<String> currentVersion() async {
    final info = await PackageInfo.fromPlatform();
    return info.version;
  }

  /// Consulta a última release; retorna `null` se já estiver atualizado.
  ///
  /// O repositório é privado, então é preciso um token do GitHub com leitura
  /// do repositório (a não ser que ele seja público).
  static Future<UpdateInfo?> check({String? token}) async {
    final response = await http.get(
      Uri.parse('https://api.github.com/repos/$_repo/releases/latest'),
      headers: {
        'Accept': 'application/vnd.github+json',
        if (token != null && token.isNotEmpty) 'Authorization': 'Bearer $token',
      },
    );
    if (response.statusCode == 404) {
      throw const UpdateException(
        'Repositório privado ou sem release. Informe um token do GitHub '
        'com acesso ao repositório.',
      );
    }
    if (response.statusCode == 401) {
      throw const UpdateException('Token do GitHub inválido.');
    }
    if (response.statusCode != 200) {
      throw UpdateException('GitHub respondeu ${response.statusCode}.');
    }
    final json = jsonDecode(response.body) as Map<String, dynamic>;
    final assets = (json['assets'] as List? ?? [])
        .whereType<Map<String, dynamic>>()
        .where((asset) => '${asset['name']}'.endsWith('.apk'))
        .toList();
    if (assets.isEmpty) return null;

    final tag = '${json['tag_name'] ?? ''}';
    final latest = tag.replaceFirst(RegExp(r'^v'), '');
    final current = await currentVersion();
    if (!_isNewer(latest, current)) return null;
    return UpdateInfo(
      version: latest,
      assetId: (assets.first['id'] as num).toInt(),
      notes: '${json['body'] ?? ''}',
    );
  }

  static bool _isNewer(String latest, String current) {
    final a = latest.split('.').map((e) => int.tryParse(e) ?? 0).toList();
    final b = current.split('.').map((e) => int.tryParse(e) ?? 0).toList();
    for (var i = 0; i < 3; i++) {
      final x = i < a.length ? a[i] : 0;
      final y = i < b.length ? b[i] : 0;
      if (x != y) return x > y;
    }
    return false;
  }

  /// Baixa o APK da release para o cache e retorna o arquivo.
  static Future<File> download(
    UpdateInfo info, {
    String? token,
    void Function(int received, int total)? onProgress,
  }) async {
    final dir = await getTemporaryDirectory();
    final file = File(
      '${dir.path}${Platform.pathSeparator}camview-${info.version}.apk',
    );
    if (await file.exists()) await file.delete();

    final client = http.Client();
    IOSink? sink;
    try {
      final request = http.Request(
        'GET',
        Uri.parse(
          'https://api.github.com/repos/$_repo/releases/assets/${info.assetId}',
        ),
      );
      request.headers['Accept'] = 'application/octet-stream';
      if (token != null && token.isNotEmpty) {
        request.headers['Authorization'] = 'Bearer $token';
      }
      final response = await client.send(request);
      if (response.statusCode != 200) {
        throw UpdateException('Download falhou (${response.statusCode}).');
      }
      final total = response.contentLength ?? 0;
      sink = file.openWrite();
      var received = 0;
      await for (final chunk in response.stream) {
        sink.add(chunk);
        received += chunk.length;
        onProgress?.call(received, total);
      }
      await sink.close();
      sink = null;
      return file;
    } finally {
      await sink?.close();
      client.close();
    }
  }

  /// Abre o instalador do Android para o APK baixado.
  static Future<void> install(File apk) async {
    if (!Platform.isAndroid) {
      throw const UpdateException(
        'Atualização pelo app disponível apenas no Android.',
      );
    }
    await _channel.invokeMethod<void>('installApk', {'path': apk.path});
  }
}
