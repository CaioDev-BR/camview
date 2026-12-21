import 'package:media_kit/media_kit.dart';

/// Ajustes do libmpv para transmissão ao vivo: decodificação por hardware,
/// baixa latência e buffer pequeno.
///
/// O media_kit não configura `hwdec`, então por padrão o vídeo HEVC é
/// decodificado na CPU - daí a sensação de lag em HD.
Future<void> applyLiveTuning(Player player) async {
  final platform = player.platform;
  if (platform is! NativePlayer) return;

  Future<void> set(String name, String value) async {
    try {
      await platform.setProperty(name, value);
    } catch (_) {
      // Opção não suportada nesta build do libmpv: ignora.
    }
  }

  await set('rtsp-transport', 'tcp');
  await set('network-timeout', '10');
  await set('hwdec', 'auto-safe');
  await set('cache', 'yes');
  await set('cache-secs', '1');
  await set('demuxer-readahead-secs', '0.3');
  await set('demuxer-max-bytes', '8MiB');
  await set('demuxer-max-back-bytes', '8MiB');
  await set('video-latency-hacks', 'yes');
}
