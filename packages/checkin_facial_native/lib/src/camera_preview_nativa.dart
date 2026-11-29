import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

/// Preview da câmera, desenhado pelo `PreviewView` do CameraX.
///
/// É um PlatformView (`AndroidView`). A câmera liga quando o widget entra na
/// árvore e desliga quando ele sai. O preview usa PlatformView, como no
/// App 1.
class CameraPreviewNativa extends StatelessWidget {
  const CameraPreviewNativa({super.key});

  /// Precisa ser igual a `CameraPreviewFactory.VIEW_TYPE` no Kotlin.
  static const viewType = 'checkin_facial_native/camera_preview';

  @override
  Widget build(BuildContext context) {
    if (defaultTargetPlatform != TargetPlatform.android) {
      return const Center(
        child: Text('O preview da câmera só existe no Android.'),
      );
    }
    return const AndroidView(
      viewType: viewType,
      creationParamsCodec: StandardMessageCodec(),
    );
  }
}
