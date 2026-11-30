import 'dart:async';
import 'dart:collection';
import 'dart:typed_data';

import '../deteccao/rosto.dart';

/// Onde os olhos ficam no rosto recortado, como fração do lado da imagem.
///
/// O modelo aprendeu com rostos alinhados por um gabarito fixo. Por isso a
/// posição dos olhos é uma propriedade do **modelo**, e fica no Dart, que
/// conhece o modelo. O Kotlin só aplica o gabarito que recebe.
///
/// "Direito" e "esquerdo" são os olhos **da pessoa**, como no ML Kit. Na
/// imagem sem espelho (a análise da câmera nunca é espelhada), o olho
/// direito da pessoa fica do lado esquerdo da imagem.
final class GabaritoDosOlhos {
  const GabaritoDosOlhos({
    required this.xOlhoDireitoDaPessoa,
    required this.xOlhoEsquerdoDaPessoa,
    required this.yDosOlhos,
  }) : assert(
         xOlhoDireitoDaPessoa < xOlhoEsquerdoDaPessoa,
         'o olho direito da pessoa fica à esquerda na imagem sem espelho',
       );

  /// O gabarito do InsightFace para 112x112 (`arcface_dst`), com os olhos
  /// em (38,2946; 51,6963) e (73,5318; 51,5014). A altura usa a média dos 2.
  ///
  /// O ArcFace e quase todas as versões abertas do MobileFaceNet treinam com
  /// este alinhamento. Um rosto alinhado de outro jeito fica fora do que o
  /// modelo viu no treino, e a similaridade da mesma pessoa cai.
  ///
  /// Fonte: https://github.com/deepinsight/insightface/blob/master/python-package/insightface/utils/face_align.py
  static const arcFace = GabaritoDosOlhos(
    xOlhoDireitoDaPessoa: 38.2946 / 112,
    xOlhoEsquerdoDaPessoa: 73.5318 / 112,
    yDosOlhos: (51.6963 + 51.5014) / 2 / 112,
  );

  final double xOlhoDireitoDaPessoa;
  final double xOlhoEsquerdoDaPessoa;
  final double yDosOlhos;
}

/// O que o Dart pede ao Kotlin no momento da captura.
final class PedidoDeRecorte {
  const PedidoDeRecorte({
    required this.tamanho,
    this.gabarito = GabaritoDosOlhos.arcFace,
  }) : assert(tamanho > 0, 'o tamanho precisa ser positivo');

  /// Lado do recorte, em pixels. É o tamanho da entrada do modelo (112 no
  /// MobileFaceNet). O gerador lê o valor do próprio modelo.
  final int tamanho;

  final GabaritoDosOlhos gabarito;
}

/// O rosto recortado e alinhado: bytes RGB crus, linha a linha, 3 bytes por
/// pixel, com [tamanho] x [tamanho] pixels.
///
/// Esta é a única "imagem" do app. Ela vive só na memória, entre a captura e
/// o modelo, e nunca é gravada: o cadastro guarda só o embedding.
final class RostoRecortado {
  RostoRecortado({required this.rgb, required this.tamanho}) {
    if (rgb.length != tamanho * tamanho * 3) {
      throw ArgumentError(
        'esperados ${tamanho * tamanho * 3} bytes para $tamanho x $tamanho '
        'RGB, recebidos ${rgb.length}',
      );
    }
  }

  final Uint8List rgb;
  final int tamanho;
}

/// O resultado de uma captura: o frame inteiro (com os fatos crus da
/// detecção) e o recorte do rosto principal.
///
/// O Kotlin entrega o frame da captura, e não só o recorte. Assim o Dart
/// decide se a captura serve com as mesmas regras da qualidade e da prova
/// de vida (1 rosto, o mesmo ID, de frente, com luz).
final class CapturaDoRosto {
  const CapturaDoRosto({required this.frame, this.recorte});

  final FrameDeRostos frame;

  /// `null` quando o frame não tem rosto ou o ML Kit não achou os olhos (o
  /// alinhamento precisa dos 2).
  final RostoRecortado? recorte;
}

/// A captura falhou do lado nativo (análise pausada, câmera fechada ou
/// pedido substituído por outro).
final class FalhaNaCaptura implements Exception {
  const FalhaNaCaptura(this.codigo, [this.mensagem]);

  final String codigo;
  final String? mensagem;

  @override
  String toString() => 'FalhaNaCaptura($codigo, $mensagem)';
}

/// Pede ao nativo o recorte do rosto do próximo frame analisado.
abstract interface class CapturadorDeRosto {
  /// Lança [FalhaNaCaptura] quando o nativo não consegue atender.
  Future<CapturaDoRosto> capturar(PedidoDeRecorte pedido);
}

/// Implementação em memória para testes: devolve as respostas da fila, na
/// ordem, e guarda os pedidos.
///
/// Uma resposta pode ser uma [CapturaDoRosto], uma exceção (lançada) ou um
/// `Completer<CapturaDoRosto>` (para o teste decidir quando a captura
/// termina).
final class CapturadorDeRostoFake implements CapturadorDeRosto {
  CapturadorDeRostoFake([Iterable<Object> respostas = const []])
    : _respostas = Queue.of(respostas);

  final Queue<Object> _respostas;
  final pedidos = <PedidoDeRecorte>[];

  void responder(Object resposta) => _respostas.add(resposta);

  @override
  Future<CapturaDoRosto> capturar(PedidoDeRecorte pedido) async {
    pedidos.add(pedido);
    if (_respostas.isEmpty) {
      throw const FalhaNaCaptura('sem-resposta', 'a fila do fake está vazia');
    }
    return switch (_respostas.removeFirst()) {
      final CapturaDoRosto captura => captura,
      final Completer<CapturaDoRosto> completer => completer.future,
      final Object erro => throw erro,
    };
  }
}
