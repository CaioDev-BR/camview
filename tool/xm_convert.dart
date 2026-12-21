import 'dart:io';

import 'package:camview/services/xm_media.dart';

/// Converte uma gravação do cartão SD em Annex-B para inspeção.
///
/// Uso: `dart run tool/xm_convert.dart <entrada.h264> <saida.hevc>`
Future<void> main(List<String> args) async {
  if (args.length < 2) {
    stderr.writeln('uso: dart run tool/xm_convert.dart <entrada> <saida>');
    exit(64);
  }
  final written = await XmMediaConverter.convertToAnnexB(
    File(args[0]),
    File(args[1]),
  );
  stdout.writeln('gravado: $written bytes em ${args[1]}');
}
