import '../coordenadas/modo_de_escala.dart';

/// Lente da câmera.
///
/// O check-in usa sempre a [frontal]. A [traseira] existe porque o frame
/// carrega a lente que o capturou, e o tipo precisa dos 2 valores. Assim a
/// conta do espelho fica igual à do App 2.
enum LenteDaCamera {
  traseira,
  frontal;

  /// O `Preview` do CameraX espelha só a câmera frontal (padrão
  /// `MIRROR_MODE_ON_FRONT_ONLY`), como um espelho de banheiro. A análise
  /// nunca é espelhada. Por isso só a frontal precisa do espelho na conta.
  ///
  /// O espelho vale só para o **desenho**. Os ângulos e as probabilidades
  /// do ML Kit vêm da imagem sem espelho e não mudam (veja
  /// `LimiaresProvaDeVida.sinalYParaEsquerda`).
  bool get espelhaPreview => this == frontal;
}

/// Comandos que o app manda para a câmera nativa.
abstract interface class ControleDaCamera {
  /// Escolhe a lente. O app só manda a frontal, para sincronizar o Kotlin
  /// com o Dart ao abrir a tela.
  Future<void> usarLente(LenteDaCamera lente);

  /// Muda o modo do preview nativo. O overlay precisa usar o mesmo modo na
  /// conta das coordenadas.
  Future<void> usarModoDeEscala(ModoDeEscala modo);
}

/// Implementação em memória para testes: guarda os comandos recebidos.
final class ControleDaCameraFake implements ControleDaCamera {
  final lentes = <LenteDaCamera>[];
  final modos = <ModoDeEscala>[];

  @override
  Future<void> usarLente(LenteDaCamera lente) async => lentes.add(lente);

  @override
  Future<void> usarModoDeEscala(ModoDeEscala modo) async => modos.add(modo);
}
