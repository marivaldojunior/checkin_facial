import 'dart:async';

import '../camera/controle_da_camera.dart';
import '../coordenadas/geometria.dart';
import '../coordenadas/rotacao_da_imagem.dart';

/// Rosto detectado num frame.
///
/// Ângulos de Euler da cabeça, em graus:
///
/// | Ângulo | Movimento | Uso na prova de vida (Fase 2) |
/// |--------|-----------|-------------------------------|
/// | X (pitch) | olhar para cima ou para baixo | — |
/// | Y (yaw) | virar a cabeça para os lados | desafio "vire a cabeça" |
/// | Z (roll) | inclinar a cabeça para o ombro | — |
///
/// A Fase 3 usa os 3 ângulos no filtro de qualidade
/// (`LimitesDeQualidade`).
///
/// Atenção com o lado: na câmera frontal o preview é espelhado, mas os dados
/// do ML Kit não são. O espelho é só do desenho (`ConversorDeCoordenadas`):
/// os ângulos ficam como o ML Kit mediu, e o desafio "vire a cabeça" e a
/// qualidade usam esse valor cru. O sinal do ângulo Y para "esquerda" e
/// "direita" está em `LimiaresProvaDeVida.sinalYParaEsquerda`.
///
/// Referencial: a caixa e o [contorno] estão na imagem **em pé** (o ML Kit
/// aplica a rotação do frame). O tamanho dessa imagem é o
/// [FrameDeRostos.larguraEmPe] × [FrameDeRostos.alturaEmPe].
///
/// As probabilidades vão de 0 a 1 e são `null` quando o ML Kit não consegue
/// calcular (por exemplo, com o rosto muito de lado). "Olho esquerdo" é o
/// olho esquerdo **da pessoa**, não o lado esquerdo da imagem.
final class Rosto {
  const Rosto({
    required this.esquerda,
    required this.topo,
    required this.direita,
    required this.base,
    required this.anguloX,
    required this.anguloY,
    required this.anguloZ,
    this.contorno = const [],
    this.probabilidadeSorriso,
    this.probabilidadeOlhoEsquerdoAberto,
    this.probabilidadeOlhoDireitoAberto,
    this.idDeRastreio,
  });

  final double esquerda;
  final double topo;
  final double direita;
  final double base;
  final double anguloX;
  final double anguloY;
  final double anguloZ;
  final List<Ponto> contorno;
  final double? probabilidadeSorriso;
  final double? probabilidadeOlhoEsquerdoAberto;
  final double? probabilidadeOlhoDireitoAberto;
  final int? idDeRastreio;

  double get largura => direita - esquerda;

  /// A caixa como [Retangulo], para o `ConversorDeCoordenadas`.
  Retangulo get caixa => Retangulo(esquerda, topo, largura, base - topo);
}

/// Resultado da detecção de um frame, com os fatos crus da câmera.
///
/// O frame carrega a própria rotação e a própria lente. A rotação muda
/// quando o aparelho gira, e o ML Kit termina cada frame com atraso. Um
/// estado global descreveria o frame errado nesses momentos.
final class FrameDeRostos {
  const FrameDeRostos({
    required this.larguraBruta,
    required this.alturaBruta,
    required this.rostos,
    this.rotacao = RotacaoDaImagem.graus0,
    this.lente = LenteDaCamera.frontal,
    this.larguraPreview,
    this.alturaPreview,
    this.luminanciaMedia,
  });

  /// Tamanho do buffer como o sensor entrega, sem rotação.
  ///
  /// Não use estes valores para medir o rosto: as caixas estão no
  /// referencial em pé. Use [larguraEmPe] e [alturaEmPe].
  final double larguraBruta;
  final double alturaBruta;

  /// Rotação que deixa o buffer em pé (`ImageInfo.rotationDegrees`).
  final RotacaoDaImagem rotacao;

  /// A lente que capturou o frame. Neste app é sempre a frontal, mas o
  /// espelho do desenho lê o valor daqui (veja o ADR 0004).
  final LenteDaCamera lente;

  /// Resolução do stream do Preview no referencial do sensor, quando o
  /// Kotlin já a conhece. Só serve para conferir que o preview e a análise
  /// têm a mesma proporção (modo de depuração).
  final double? larguraPreview;
  final double? alturaPreview;

  /// Rostos com as caixas e os contornos no referencial da imagem em pé.
  final List<Rosto> rostos;

  /// Largura da imagem depois da rotação. É o referencial das caixas, e a
  /// qualidade mede a fração do rosto e a margem da borda com ela.
  double get larguraEmPe => rotacao.trocaLados ? alturaBruta : larguraBruta;

  double get alturaEmPe => rotacao.trocaLados ? larguraBruta : alturaBruta;

  /// Média do plano Y do frame inteiro, de 0 (preto) a 255 (branco). O
  /// Kotlin mede e o `AvaliadorDeQualidade` decide o que é "pouca luz".
  ///
  /// É `null` quando a fonte não mede a luz (os fakes dos testes antigos,
  /// por exemplo). A fonte nativa sempre preenche o valor.
  final double? luminanciaMedia;

  /// O maior rosto do frame: o mais perto da câmera, e o único com contorno.
  Rosto? get principal => rostos.isEmpty
      ? null
      : rostos.reduce((a, b) => a.largura >= b.largura ? a : b);
}

/// Fonte dos frames analisados (câmera nativa ou fake de teste).
abstract interface class FonteDeRostos {
  Stream<FrameDeRostos> get frames;
}

/// Implementação em memória para testes.
final class FonteDeRostosFake implements FonteDeRostos {
  final _controller = StreamController<FrameDeRostos>.broadcast();

  void emitir(FrameDeRostos frame) => _controller.add(frame);

  Future<void> fechar() => _controller.close();

  @override
  Stream<FrameDeRostos> get frames => _controller.stream;
}
