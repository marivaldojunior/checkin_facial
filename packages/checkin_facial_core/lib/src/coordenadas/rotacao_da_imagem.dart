/// Rotação, no sentido horário, que deixa o buffer da câmera "em pé".
///
/// É o `ImageInfo.rotationDegrees` do CameraX. Não confunda com o
/// `targetRotation` dos use cases: ele é uma constante `Surface.ROTATION_*`
/// (0, 1, 2, 3) que diz a orientação do display. O CameraX calcula este
/// valor a partir do `targetRotation` e da orientação do sensor.
///
/// Valores comuns num celular (sensor traseiro a 90°, frontal a 270°):
///
/// - em pé (`ROTATION_0`): traseira 90, frontal 270;
/// - paisagem (`ROTATION_90`): traseira 0, frontal 0;
/// - paisagem invertida (`ROTATION_270`): traseira 180, frontal 180.
///
/// Fonte: https://developer.android.com/media/camera/camerax/orientation-rotation
enum RotacaoDaImagem {
  graus0(0),
  graus90(90),
  graus180(180),
  graus270(270);

  const RotacaoDaImagem(this.graus);

  final int graus;

  /// Converte o número que vem do Kotlin. Aceita valores fora de 0..359
  /// (por exemplo, -90 ou 450) e lança [ArgumentError] se o valor não for
  /// múltiplo de 90: isso indica um erro na ponte, não um frame válido.
  static RotacaoDaImagem deGraus(int graus) => switch (graus % 360) {
    0 => graus0,
    90 => graus90,
    180 => graus180,
    270 => graus270,
    _ => throw ArgumentError.value(
      graus,
      'graus',
      'precisa ser múltiplo de 90',
    ),
  };

  /// Em 90° e 270°, a largura e a altura trocam de lugar na imagem em pé.
  bool get trocaLados => this == graus90 || this == graus270;
}
