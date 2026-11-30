import 'dart:typed_data';

import 'captura.dart';
import 'embedding.dart';

/// Como o modelo espera os pixels. Cada modelo foi treinado com uma regra, e
/// uma regra errada não dá erro: ela só piora a similaridade em silêncio.
///
/// O padrão é o do MobileFaceNet e do ArcFace do InsightFace:
/// `(pixel - 127,5) / 128`, em RGB. Confira no repositório de onde veio o
/// seu modelo (veja `app/assets/modelos/README.md`).
final class NormalizacaoDePixels {
  const NormalizacaoDePixels({
    this.media = 127.5,
    this.divisor = 128,
    this.bgr = false,
  });

  final double media;
  final double divisor;

  /// Troca a ordem dos canais para BGR. Armadilha comum: modelos treinados
  /// com o OpenCV (`cv2.imread`) leem BGR. O recorte do Kotlin é sempre RGB.
  final bool bgr;
}

/// Converte o recorte RGB (bytes de 0 a 255) na entrada do modelo: um vetor
/// `float32` no formato NHWC `[1, tamanho, tamanho, 3]`, já achatado.
///
/// Fica no `_core` (Dart puro) para ter teste sem o TFLite. O gerador do app
/// chama esta função dentro do isolate.
Float32List prepararEntrada(
  RostoRecortado rosto, [
  NormalizacaoDePixels normalizacao = const NormalizacaoDePixels(),
]) {
  final rgb = rosto.rgb;
  final saida = Float32List(rgb.length);
  final media = normalizacao.media;
  final divisor = normalizacao.divisor;
  for (var i = 0; i < rgb.length; i += 3) {
    final r = (rgb[i] - media) / divisor;
    final g = (rgb[i + 1] - media) / divisor;
    final b = (rgb[i + 2] - media) / divisor;
    if (normalizacao.bgr) {
      saida[i] = b;
      saida[i + 1] = g;
      saida[i + 2] = r;
    } else {
      saida[i] = r;
      saida[i + 1] = g;
      saida[i + 2] = b;
    }
  }
  return saida;
}

/// Gera o embedding de um rosto recortado.
///
/// O app usa o TFLite num isolate (`GeradorDeEmbeddingTflite`). Os testes
/// usam o [GeradorDeEmbeddingFake].
abstract interface class GeradorDeEmbedding {
  /// Lado da entrada do modelo, em pixels. O pedido de recorte usa este
  /// valor: quem sabe o tamanho é o modelo, não o Kotlin.
  int get tamanhoDeEntrada;

  /// Tamanho do vetor de saída (128 ou 192 nas versões comuns do
  /// MobileFaceNet).
  int get dimensao;

  /// Onde o modelo espera os olhos. Vai no pedido de recorte junto com o
  /// [tamanhoDeEntrada]: o alinhamento faz parte do modelo.
  GabaritoDosOlhos get gabarito;

  /// Identifica o arquivo do modelo. O cadastro guarda este valor: um
  /// embedding de um modelo não se compara com o de outro modelo.
  String get idDoModelo;

  /// O embedding **cru**, como o modelo devolve. Quem compara normaliza.
  ///
  /// Lança [ArgumentError] se o recorte não tiver o [tamanhoDeEntrada].
  Future<Embedding> gerar(RostoRecortado rosto);

  /// Libera o modelo (e o isolate, no app).
  Future<void> fechar();
}

/// Situação do modelo no aparelho. O arquivo do modelo não vem com o
/// repositório (veja o ADR 0005), e o app precisa funcionar sem ele.
sealed class DisponibilidadeDoModelo {
  const DisponibilidadeDoModelo();
}

final class ModeloPronto extends DisponibilidadeDoModelo {
  const ModeloPronto(this.gerador);

  final GeradorDeEmbedding gerador;
}

/// O arquivo não está no pacote do app.
final class ModeloAusente extends DisponibilidadeDoModelo {
  const ModeloAusente(this.caminho);

  final String caminho;
}

/// O arquivo existe, mas não é um modelo que o app sabe usar (formato da
/// entrada ou da saída diferente, ou arquivo corrompido).
final class ModeloInvalido extends DisponibilidadeDoModelo {
  const ModeloInvalido(this.detalhe);

  final String detalhe;
}

/// Gerador determinístico para os testes.
///
/// Divide os bytes do recorte em [dimensao] blocos e usa a média de cada
/// bloco, centrada em zero. Assim:
///
/// - o mesmo recorte dá sempre o mesmo vetor;
/// - recortes parecidos dão vetores parecidos (similaridade perto de 1);
/// - os testes montam "outra pessoa" com outro padrão de bytes.
///
/// [falha] faz o [gerar] lançar o erro, para testar a falha do modelo.
final class GeradorDeEmbeddingFake implements GeradorDeEmbedding {
  GeradorDeEmbeddingFake({
    this.tamanhoDeEntrada = 112,
    this.dimensao = 8,
    this.idDoModelo = 'fake-v1',
    this.gabarito = GabaritoDosOlhos.arcFace,
    this.falha,
  });

  @override
  final int tamanhoDeEntrada;

  @override
  final int dimensao;

  @override
  final String idDoModelo;

  @override
  final GabaritoDosOlhos gabarito;

  Object? falha;

  /// Quantas vezes o [gerar] rodou.
  int chamadas = 0;

  bool fechado = false;

  @override
  Future<Embedding> gerar(RostoRecortado rosto) async {
    chamadas++;
    if (falha case final erro?) throw erro;
    if (rosto.tamanho != tamanhoDeEntrada) {
      throw ArgumentError(
        'o modelo espera $tamanhoDeEntrada px, recebeu ${rosto.tamanho}',
      );
    }
    final bytes = rosto.rgb;
    final porBloco = bytes.length ~/ dimensao;
    return Embedding([
      for (var d = 0; d < dimensao; d++)
        _media(bytes, d * porBloco, (d + 1) * porBloco) - 127.5,
    ]);
  }

  static double _media(Uint8List bytes, int inicio, int fim) {
    var soma = 0;
    for (var i = inicio; i < fim; i++) {
      soma += bytes[i];
    }
    return soma / (fim - inicio);
  }

  @override
  Future<void> fechar() async => fechado = true;
}
