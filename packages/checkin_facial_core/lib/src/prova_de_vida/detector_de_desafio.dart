import '../biometria/biometria.dart';
import '../deteccao/rosto.dart';

/// Limiares da prova de vida. Os valores são um ponto de partida e precisam
/// de calibração no aparelho, com pessoas e luzes diferentes.
abstract final class LimiaresProvaDeVida {
  /// Acima deste valor, o olho conta como aberto.
  ///
  /// Com o olho aberto, o ML Kit costuma dar de 0,9 a 1,0. O limiar fica mais
  /// baixo para aceitar olhos pequenos ou óculos.
  static const olhoAberto = 0.7;

  /// Abaixo deste valor, o olho conta como fechado.
  ///
  /// O intervalo entre [olhoFechado] e [olhoAberto] é uma histerese: um valor
  /// no meio (0,5, por exemplo) não muda a fase da piscada. Sem essa folga, o
  /// ruído perto de um limiar único pode simular uma piscada.
  static const olhoFechado = 0.3;

  /// Acima deste valor, o frame conta como sorriso. Um rosto neutro costuma
  /// ficar abaixo de 0,2, e um sorriso claro passa de 0,9.
  static const sorriso = 0.8;

  /// Frames seguidos com sorriso para aprovar o desafio. Um frame isolado
  /// pode ser ruído; com o modo `FAST` (cerca de 15 a 30 frames por segundo),
  /// 3 frames são de 100 a 200 ms de sorriso.
  static const framesComSorriso = 3;

  /// Ângulo Y (em graus) que a cabeça precisa passar no lado pedido. Uma
  /// pessoa parada de frente fica entre -10° e 10°; 25° pede um movimento
  /// claro sem tirar o rosto do alcance do ML Kit (que perde o rosto perto
  /// de 45° a 60°).
  static const anguloCabeca = 25.0;

  /// Sinal do ângulo Y quando a pessoa vira a cabeça para a **esquerda dela**.
  ///
  /// Pela documentação do ML Kit, o Y é positivo quando o rosto olha para a
  /// direita da câmera, e negativo quando olha para a esquerda
  /// (https://developers.google.com/ml-kit/vision/face-detection/face-detection-concepts).
  /// A imagem que o ML Kit analisa não é espelhada, e o lado direito dessa
  /// imagem é o lado esquerdo da pessoa. Por isso o valor é `1`.
  ///
  /// O espelho da tela **não** muda este sinal. O `PreviewView` espelha só
  /// os pixels do preview da frontal, e o `ConversorDeCoordenadas` espelha só
  /// o desenho. O ângulo vem do ML Kit, medido na imagem sem espelho. Por
  /// isso o desafio "vire a cabeça" ([DetectorDeVirada]) e a qualidade
  /// (`LimitesDeQualidade.anguloMaximoY`) usam o valor cru do ML Kit. Não
  /// inverta este sinal por causa do espelho: o desenho já cuida disso.
  ///
  /// A rotação do aparelho também não muda o sinal: o ML Kit mede o ângulo
  /// na imagem em pé (ele recebe a rotação do frame).
  ///
  /// **Confira no aparelho**: abra a tela de detecção, vire a cabeça para a
  /// sua esquerda e veja o sinal do Y. Se for negativo, troque para `-1`.
  static const sinalYParaEsquerda = 1;
}

/// Reconhece um desafio a partir da sequência de rostos.
///
/// Cada desafio tem o próprio detector, com estado interno (fase da piscada,
/// contagem de frames). A máquina de estados cria um detector novo para cada
/// desafio, para que um frame do desafio anterior não conte no próximo.
sealed class DetectorDeDesafio {
  DetectorDeDesafio();

  factory DetectorDeDesafio.para(Desafio desafio) => switch (desafio) {
    Piscar() => DetectorDePiscada(),
    Sorrir() => DetectorDeSorriso(),
    VirarCabeca(:final lado) => DetectorDeVirada(lado),
  };

  /// Recebe o rosto principal de um frame. Devolve `true` quando o desafio
  /// está concluído.
  bool processar(Rosto rosto);
}

enum _FasePiscada { esperandoAbertos, esperandoFechados, esperandoReabertos }

/// Piscar = olhos abertos → fechados → abertos.
///
/// A sequência começa com os olhos **abertos**. Assim, uma foto com os olhos
/// fechados não passa: ela nunca mostra a abertura inicial.
final class DetectorDePiscada extends DetectorDeDesafio {
  var _fase = _FasePiscada.esperandoAbertos;

  @override
  bool processar(Rosto rosto) {
    final esquerdo = rosto.probabilidadeOlhoEsquerdoAberto;
    final direito = rosto.probabilidadeOlhoDireitoAberto;
    // Sem probabilidade (rosto de lado), o frame não diz nada. Ele não avança
    // e não volta a fase.
    if (esquerdo == null || direito == null) return false;

    // Os 2 olhos precisam concordar. Uma piscada de um olho só conta como
    // "olhos abertos", e o ruído de um olho só não simula a piscada.
    final abertos =
        esquerdo > LimiaresProvaDeVida.olhoAberto &&
        direito > LimiaresProvaDeVida.olhoAberto;
    final fechados =
        esquerdo < LimiaresProvaDeVida.olhoFechado &&
        direito < LimiaresProvaDeVida.olhoFechado;

    switch (_fase) {
      case _FasePiscada.esperandoAbertos when abertos:
        _fase = _FasePiscada.esperandoFechados;
      case _FasePiscada.esperandoFechados when fechados:
        _fase = _FasePiscada.esperandoReabertos;
      case _FasePiscada.esperandoReabertos when abertos:
        return true;
      default:
        break;
    }
    return false;
  }
}

/// Sorrir = probabilidade de sorriso acima do limiar em
/// [LimiaresProvaDeVida.framesComSorriso] frames seguidos.
///
/// Limite conhecido: uma foto de uma pessoa sorrindo passa neste desafio
/// sozinho. A proteção vem da combinação: os outros 2 desafios, em ordem
/// aleatória, pedem movimento.
final class DetectorDeSorriso extends DetectorDeDesafio {
  var _seguidos = 0;

  @override
  bool processar(Rosto rosto) {
    final sorriso = rosto.probabilidadeSorriso;
    // Aqui o `null` zera a contagem: "seguidos" quer dizer sem falha no meio.
    if (sorriso != null && sorriso > LimiaresProvaDeVida.sorriso) {
      _seguidos++;
    } else {
      _seguidos = 0;
    }
    return _seguidos >= LimiaresProvaDeVida.framesComSorriso;
  }
}

/// Virar a cabeça = o ângulo Y passa do limiar no lado pedido.
///
/// O lado errado não conta e não reprova: a pessoa pode errar e corrigir
/// dentro do prazo.
final class DetectorDeVirada extends DetectorDeDesafio {
  DetectorDeVirada(this.lado);

  final LadoCabeca lado;

  @override
  bool processar(Rosto rosto) {
    final sinal = switch (lado) {
      LadoCabeca.esquerda => LimiaresProvaDeVida.sinalYParaEsquerda,
      LadoCabeca.direita => -LimiaresProvaDeVida.sinalYParaEsquerda,
    };
    return rosto.anguloY * sinal > LimiaresProvaDeVida.anguloCabeca;
  }
}
