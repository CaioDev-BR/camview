import 'dart:io';

import 'package:camview/services/dvrip_client.dart';

/// Testa o protocolo DVRIP contra uma câmera real.
///
/// Uso:
///   `dart run tool/dvrip_probe.dart <ip> <usuario> <senha> [porta] [segundos]`
Future<void> main(List<String> args) async {
  if (args.length < 3) {
    stderr.writeln(
      'uso: dart run tool/dvrip_probe.dart <ip> <usuario> <senha> [porta] [segundos]',
    );
    exit(64);
  }
  final client = DvripClient(
    host: args[0],
    port: args.length > 3 ? int.parse(args[3]) : 34567,
    username: args[1],
    password: args[2],
  );
  final seconds = args.length > 4 ? int.parse(args[4]) : 8;
  try {
    final ok = await client.login();
    stdout.writeln('login: $ok');
    if (!ok) return;
    stdout.writeln('sessao: ${client.sessionHex}');

    final info = await client.getInfo('General');
    stdout.writeln('General: Ret=${info?['Ret']}');

    final encode = await client.getInfo('Simplify.Encode');
    if (encode != null && encode['Ret'] == 100) {
      stdout.writeln('Simplify.Encode: ${encode['Simplify.Encode']}');
    } else {
      stdout.writeln('Simplify.Encode: Ret=${encode?['Ret']}');
    }

    final subscribed = await client.subscribeAlarms();
    stdout.writeln('alarmes: $subscribed');
    client.alarms.listen((event) => stdout.writeln('ALARME: $event'));

    stdout.writeln('ouvindo por $seconds s...');
    await Future<void>.delayed(Duration(seconds: seconds));
  } finally {
    client.close();
  }
}
