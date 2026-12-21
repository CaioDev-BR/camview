import 'dart:io';

import 'package:camview/services/dvrip_client.dart';

/// Lista (e opcionalmente baixa) arquivos do cartão SD de uma câmera.
///
/// Uso:
///   `dart run tool/sd_probe.dart <ip> <usuario> <senha> [dias] [baixar]`
Future<void> main(List<String> args) async {
  if (args.length < 3) {
    stderr.writeln(
      'uso: dart run tool/sd_probe.dart <ip> <usuario> <senha> [dias] [baixar]',
    );
    exit(64);
  }
  final days = args.length > 3 ? int.parse(args[3]) : 1;
  final shouldDownload = args.length > 4 && args[4] == 'baixar';
  final client = DvripClient(
    host: args[0],
    port: 34567,
    username: args[1],
    password: args[2],
  );
  try {
    if (!await client.login()) {
      stdout.writeln('login falhou');
      return;
    }
    final end = DateTime.now();
    final begin = end.subtract(Duration(days: days));

    final videos = await client.queryFiles(begin: begin, end: end);
    stdout.writeln('videos: ${videos.length}');
    for (final file in videos.take(8)) {
      stdout.writeln('  ${file['FileName']} | ${file['BeginTime']} -> '
          '${file['EndTime']} | FileLength=${file['FileLength']} '
          '(${file['FileLength'].runtimeType})');
    }
    if (videos.isNotEmpty) {
      stdout.writeln('campos: ${videos.first.keys.join(', ')}');
    }

    final photos = await client.queryFiles(begin: begin, end: end, type: 'jpg');
    final jpgs = photos
        .where((f) => '${f['FileName']}'.toLowerCase().endsWith('.jpg'))
        .toList();
    stdout.writeln('fotos .jpg: ${jpgs.length}');
    for (final photo in jpgs.take(5)) {
      stdout.writeln('  ${photo['FileName']} | ${photo['BeginTime']}');
    }

    if (shouldDownload && jpgs.isNotEmpty) {
      final photo = jpgs.first;
      final target = '${Directory.systemTemp.path}\\sd_photo.jpg';
      stdout.writeln('baixando ${photo['FileName']} -> $target');
      final photoBegin = DateTime.parse(photo['BeginTime'] as String)
          .subtract(const Duration(seconds: 10));
      final photoEnd = DateTime.parse(photo['EndTime'] as String)
          .add(const Duration(seconds: 10));
      await client.downloadFile(
        fileName: photo['FileName'] as String,
        begin: photoBegin,
        end: photoEnd,
        targetPath: target,
        onProgress: (bytes) => stdout.write('\r$bytes bytes'),
      );
      stdout.writeln('\nfoto baixada: ${File(target).lengthSync()} bytes');
    }

    if (shouldDownload && videos.isNotEmpty) {
      final requested = args.length > 5 ? int.parse(args[5]) : 0;
      final index = requested < 0
          ? videos.length + requested
          : requested.clamp(0, videos.length - 1);
      final file = videos[index];
      final target =
          '${Directory.systemTemp.path}\\sd_test.h264';
      stdout.writeln('baixando ${file['FileName']} -> $target');
      await client.downloadFile(
        fileName: file['FileName'] as String,
        begin: DateTime.parse(file['BeginTime'] as String),
        end: DateTime.parse(file['EndTime'] as String),
        targetPath: target,
        onProgress: (bytes) => stdout.write('\r$bytes bytes'),
      );
      stdout.writeln('\nbaixado: ${File(target).lengthSync()} bytes');
    }
  } finally {
    client.close();
  }
}
