import 'package:checkin_facial_app/src/infra/fonte_de_rostos_nativa.dart';
import 'package:checkin_facial_core/checkin_facial_core.dart';
import 'package:checkin_facial_native/checkin_facial_native.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  FrameDeRostosMsg msg({
    int rotacao = 270,
    bool frontal = true,
    int? larguraPreview,
  }) => FrameDeRostosMsg(
    larguraBruta: 1280,
    alturaBruta: 960,
    rotacaoGraus: rotacao,
    lenteFrontal: frontal,
    larguraPreview: larguraPreview,
    alturaPreview: larguraPreview == null ? null : 1080,
    rostos: [
      RostoMsg(
        retangulo: RetanguloMsg(
          esquerda: 300,
          topo: 400,
          direita: 600,
          base: 800,
        ),
        anguloX: 2,
        anguloY: -18,
        anguloZ: 1,
        contorno: [PontoMsg(x: 300, y: 400), PontoMsg(x: 600, y: 800)],
        probabilidadeSorriso: 0.4,
        idDeRastreio: 7,
      ),
    ],
    timestampMs: 0,
    luminanciaMedia: 110,
  );

  test('mantém o tamanho bruto e converte a rotação e a lente', () {
    final frame = FonteDeRostosNativa.converter(msg(larguraPreview: 1440));

    expect(frame.larguraBruta, 1280);
    expect(frame.alturaBruta, 960);
    expect(frame.rotacao, RotacaoDaImagem.graus270);
    expect(frame.lente, LenteDaCamera.frontal);
    expect(frame.larguraPreview, 1440);
    expect(frame.alturaPreview, 1080);
    // O tamanho em pé (para a qualidade) sai do frame, no `_core`.
    expect(frame.larguraEmPe, 960);
    expect(frame.alturaEmPe, 1280);
  });

  test('o rosto, o contorno e a luz passam sem mudança', () {
    final frame = FonteDeRostosNativa.converter(msg());
    final rosto = frame.rostos.single;

    expect(rosto.caixa, const Retangulo(300, 400, 300, 400));
    expect(rosto.contorno, const [Ponto(300, 400), Ponto(600, 800)]);
    // O ângulo Y vai cru: o espelho da frontal não troca o sinal.
    expect(rosto.anguloY, -18);
    expect(rosto.probabilidadeSorriso, 0.4);
    expect(rosto.idDeRastreio, 7);
    expect(frame.luminanciaMedia, 110);
    expect(frame.larguraPreview, isNull);
  });

  test('a lente traseira vira LenteDaCamera.traseira', () {
    expect(
      FonteDeRostosNativa.converter(msg(frontal: false)).lente,
      LenteDaCamera.traseira,
    );
  });

  test('uma rotação inválida é um erro da ponte', () {
    expect(
      () => FonteDeRostosNativa.converter(msg(rotacao: 45)),
      throwsArgumentError,
    );
  });
}
