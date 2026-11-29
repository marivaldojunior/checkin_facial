import 'dart:async';
import 'dart:math' as math;

/// Ponto em pixels da imagem analisada.
final class Ponto {
  const Ponto(this.x, this.y);

  final double x;
  final double y;

  @override
  bool operator ==(Object other) =>
      other is Ponto && other.x == x && other.y == y;

  @override
  int get hashCode => Object.hash(x, y);

  @override
  String toString() => 'Ponto($x, $y)';
}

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
/// do ML Kit não são. O sinal do ângulo Y para "esquerda" e "direita" precisa
/// ser conferido no aparelho (veja `LimiaresProvaDeVida.sinalYParaEsquerda`).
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
}

/// Resultado da detecção de um frame.
final class FrameDeRostos {
  const FrameDeRostos({
    required this.larguraImagem,
    required this.alturaImagem,
    required this.rostos,
    this.luminanciaMedia,
  });

  /// Tamanho da imagem analisada, na orientação "em pé".
  final double larguraImagem;
  final double alturaImagem;
  final List<Rosto> rostos;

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

/// Converte pontos da imagem analisada para a tela, no modo `FILL_CENTER` do
/// `PreviewView`, com espelhamento para a câmera frontal.
///
/// É a mesma conta do App 2 (tradutor_visual), onde a explicação completa
/// está. A diferença aqui é o [espelhar]: o preview da câmera frontal aparece
/// como um espelho, e as coordenadas do ML Kit não.
final class ConversorDeCoordenadas {
  const ConversorDeCoordenadas({
    required this.larguraImagem,
    required this.alturaImagem,
    required this.larguraTela,
    required this.alturaTela,
    this.espelhar = true,
  });

  final double larguraImagem;
  final double alturaImagem;
  final double larguraTela;
  final double alturaTela;
  final bool espelhar;

  double get escala =>
      math.max(larguraTela / larguraImagem, alturaTela / alturaImagem);

  Ponto paraTela(Ponto naImagem) {
    final x = naImagem.x * escala + (larguraTela - larguraImagem * escala) / 2;
    final y = naImagem.y * escala + (alturaTela - alturaImagem * escala) / 2;
    return Ponto(espelhar ? larguraTela - x : x, y);
  }
}
