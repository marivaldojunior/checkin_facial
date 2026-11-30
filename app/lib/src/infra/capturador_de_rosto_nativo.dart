import 'package:checkin_facial_core/checkin_facial_core.dart';
import 'package:checkin_facial_native/checkin_facial_native.dart';
import 'package:flutter/services.dart';

import 'fonte_de_rostos_nativa.dart';

/// Adaptador entre o plugin e a interface `CapturadorDeRosto` do `_core`.
///
/// Os bytes do recorte passam pela memória e vão direto para o modelo. Este
/// adaptador não grava nada: o app nunca guarda a imagem do rosto.
final class CapturadorDeRostoNativo implements CapturadorDeRosto {
  CapturadorDeRostoNativo({PlataformaNativa? plataforma})
    : _plataforma = plataforma ?? PlataformaNativa();

  final PlataformaNativa _plataforma;

  @override
  Future<CapturaDoRosto> capturar(PedidoDeRecorte pedido) async {
    final CapturaDeRostoMsg msg;
    try {
      msg = await _plataforma.capturarRosto(
        PedidoDeRecorteMsg(
          tamanho: pedido.tamanho,
          xOlhoDireitoDaPessoa: pedido.gabarito.xOlhoDireitoDaPessoa,
          xOlhoEsquerdoDaPessoa: pedido.gabarito.xOlhoEsquerdoDaPessoa,
          yDosOlhos: pedido.gabarito.yDosOlhos,
        ),
      );
    } on PlatformException catch (erro) {
      throw FalhaNaCaptura(erro.code, erro.message);
    }
    return converter(msg);
  }

  /// Público para os testes do adaptador. O frame usa a mesma conversão da
  /// fonte de rostos, para a captura e o stream terem as mesmas regras.
  static CapturaDoRosto converter(CapturaDeRostoMsg msg) {
    final rgb = msg.rgb;
    try {
      return CapturaDoRosto(
        frame: FonteDeRostosNativa.converter(msg.frame),
        recorte: rgb == null
            ? null
            : RostoRecortado(rgb: rgb, tamanho: msg.tamanho),
      );
    } on ArgumentError catch (erro) {
      // Um número de bytes errado indica um erro na ponte, e não um rosto
      // ruim. Vira uma falha de captura, que o fluxo conta como tentativa.
      throw FalhaNaCaptura('recorte-invalido', '$erro');
    }
  }
}
