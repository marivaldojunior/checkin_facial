import 'package:checkin_facial_core/checkin_facial_core.dart';
import 'package:checkin_facial_native/checkin_facial_native.dart';

/// Adaptador entre o plugin e a interface do `_core`: converte os tipos do
/// Pigeon (`...Msg`) nos tipos do domínio.
///
/// Aqui só os tipos mudam: o tamanho continua bruto e a rotação continua a
/// do frame. O tamanho em pé (para a qualidade) e a conta da tela ficam no
/// `_core` (`FrameDeRostos.larguraEmPe` e `ConversorDeCoordenadas`). Assim
/// as 2 contas usam a mesma rotação e são testadas sem Flutter.
final class FonteDeRostosNativa implements FonteDeRostos {
  FonteDeRostosNativa({PlataformaNativa? plataforma})
    : _plataforma = plataforma ?? PlataformaNativa();

  final PlataformaNativa _plataforma;

  @override
  Stream<FrameDeRostos> get frames => _plataforma.frames.map(converter);

  /// Público para os testes do adaptador.
  static FrameDeRostos converter(FrameDeRostosMsg msg) => FrameDeRostos(
    larguraBruta: msg.larguraBruta.toDouble(),
    alturaBruta: msg.alturaBruta.toDouble(),
    rotacao: RotacaoDaImagem.deGraus(msg.rotacaoGraus),
    lente: msg.lenteFrontal ? LenteDaCamera.frontal : LenteDaCamera.traseira,
    larguraPreview: msg.larguraPreview?.toDouble(),
    alturaPreview: msg.alturaPreview?.toDouble(),
    luminanciaMedia: msg.luminanciaMedia,
    rostos: [
      for (final r in msg.rostos)
        Rosto(
          esquerda: r.retangulo.esquerda,
          topo: r.retangulo.topo,
          direita: r.retangulo.direita,
          base: r.retangulo.base,
          anguloX: r.anguloX,
          // O ângulo vai cru, sem trocar o sinal por causa do espelho da
          // frontal: o espelho é só do desenho (veja
          // `LimiaresProvaDeVida.sinalYParaEsquerda`).
          anguloY: r.anguloY,
          anguloZ: r.anguloZ,
          contorno: [for (final p in r.contorno) Ponto(p.x, p.y)],
          probabilidadeSorriso: r.probabilidadeSorriso,
          probabilidadeOlhoEsquerdoAberto: r.probabilidadeOlhoEsquerdoAberto,
          probabilidadeOlhoDireitoAberto: r.probabilidadeOlhoDireitoAberto,
          idDeRastreio: r.idDeRastreio,
        ),
    ],
  );
}
