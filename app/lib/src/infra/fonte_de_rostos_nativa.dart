import 'package:checkin_facial_core/checkin_facial_core.dart';
import 'package:checkin_facial_native/checkin_facial_native.dart';

/// Adaptador entre o plugin e a interface do `_core`: converte os tipos do
/// Pigeon (`...Msg`) nos tipos do domínio.
final class FonteDeRostosNativa implements FonteDeRostos {
  FonteDeRostosNativa({PlataformaNativa? plataforma})
    : _plataforma = plataforma ?? PlataformaNativa();

  final PlataformaNativa _plataforma;

  @override
  Stream<FrameDeRostos> get frames => _plataforma.frames.map(
    (msg) => FrameDeRostos(
      larguraImagem: msg.larguraImagem.toDouble(),
      alturaImagem: msg.alturaImagem.toDouble(),
      luminanciaMedia: msg.luminanciaMedia,
      rostos: [
        for (final r in msg.rostos)
          Rosto(
            esquerda: r.retangulo.esquerda,
            topo: r.retangulo.topo,
            direita: r.retangulo.direita,
            base: r.retangulo.base,
            anguloX: r.anguloX,
            anguloY: r.anguloY,
            anguloZ: r.anguloZ,
            contorno: [for (final p in r.contorno) Ponto(p.x, p.y)],
            probabilidadeSorriso: r.probabilidadeSorriso,
            probabilidadeOlhoEsquerdoAberto: r.probabilidadeOlhoEsquerdoAberto,
            probabilidadeOlhoDireitoAberto: r.probabilidadeOlhoDireitoAberto,
            idDeRastreio: r.idDeRastreio,
          ),
      ],
    ),
  );
}
