import 'dart:io';
import 'dart:typed_data';

/// Converte gravações do cartão SD (formato proprietário XM) em um stream
/// de vídeo Annex-B que players comuns (mpv/VLC) conseguem abrir.
///
/// As gravações intercalam frames assim:
///   `00 00 01 <tipo>` + cabeçalho de 8 ou 16 bytes + payload
/// onde tipo 0xFC = I-frame (HEVC), 0xFD = P-frame, 0xFA = áudio G.711,
/// 0xF9 = informações. O payload de vídeo já é Annex-B.
class XmMediaConverter {
  /// Converte [input] em [output] e retorna os bytes de vídeo gravados.
  static Future<int> convertToAnnexB(File input, File output) async {
    final result = convertBytes(await input.readAsBytes());
    await output.writeAsBytes(result);
    return result.length;
  }

  /// Versão pura (sem I/O), adequada para rodar em outro isolate.
  static Uint8List convertBytes(Uint8List bytes) {
    final builder = BytesBuilder(copy: false);
    var index = 0;
    while (index + 4 <= bytes.length) {
      final isMarker = bytes[index] == 0 &&
          bytes[index + 1] == 0 &&
          bytes[index + 2] == 1 &&
          bytes[index + 3] >= 0xF9 &&
          bytes[index + 3] <= 0xFE;
      if (!isMarker) {
        index++;
        continue;
      }
      final type = bytes[index + 3];
      final header = ByteData.sublistView(bytes, index);
      int headerLength;
      int payloadLength;
      switch (type) {
        case 0xFC: // I-frame de vídeo
        case 0xFE: // JPEG
          headerLength = 16;
          if (index + headerLength > bytes.length) {
            return builder.takeBytes();
          }
          payloadLength = header.getUint32(12, Endian.little);
        case 0xFD: // P-frame de vídeo
          headerLength = 8;
          if (index + headerLength > bytes.length) {
            return builder.takeBytes();
          }
          payloadLength = header.getUint32(4, Endian.little);
        case 0xFA: // áudio
        case 0xF9: // informações
          headerLength = 8;
          if (index + headerLength > bytes.length) {
            return builder.takeBytes();
          }
          payloadLength = header.getUint16(6, Endian.little);
        default:
          headerLength = 8;
          payloadLength = 0;
      }
      final end = index + headerLength + payloadLength;
      if (end > bytes.length || payloadLength < 0) {
        return builder.takeBytes();
      }
      if (type == 0xFC || type == 0xFD) {
        builder.add(bytes.sublist(index + headerLength, end));
      }
      index = end;
    }
    return builder.takeBytes();
  }
}
