import 'package:material_ui/material_ui.dart';
import 'package:media_kit_video/media_kit_video.dart';

/// Exibe o vídeo de uma câmera, opcionalmente recortando uma das lentes.
///
/// Câmeras duplas Xiongmai empilham as lentes verticalmente no mesmo stream
/// (ex.: 2304x2592 = duas imagens 2304x1296). Com [lens] >= 0 mostramos apenas
/// a metade correspondente; com [lens] = -1, o stream completo.
class LensView extends StatelessWidget {
  const LensView({
    super.key,
    required this.controller,
    this.lens = -1,
    this.lenses = 1,
  });

  final VideoController controller;
  final int lens;
  final int lenses;

  @override
  Widget build(BuildContext context) {
    if (lens < 0 || lenses <= 1) {
      return Video(
        controller: controller,
        controls: NoVideoControls,
        fit: BoxFit.contain,
      );
    }
    return ClipRect(
      child: LayoutBuilder(
        builder: (context, constraints) {
          final width = constraints.maxWidth;
          final height = constraints.maxHeight;
          if (!width.isFinite || !height.isFinite) {
            return const SizedBox.shrink();
          }
          final totalHeight = height * lenses;
          final alignment =
              lenses == 1 ? 0.0 : -1 + (2 * lens) / (lenses - 1);
          return OverflowBox(
            alignment: Alignment(0, alignment),
            minWidth: width,
            maxWidth: width,
            minHeight: totalHeight,
            maxHeight: totalHeight,
            child: SizedBox(
              width: width,
              height: totalHeight,
              child: Video(
                controller: controller,
                controls: NoVideoControls,
                fit: BoxFit.fill,
              ),
            ),
          );
        },
      ),
    );
  }
}
