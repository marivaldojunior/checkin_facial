import 'package:checkin_facial_core/checkin_facial_core.dart';
import 'package:test/test.dart';

void main() {
  Rosto rosto(double esquerda, double direita) => Rosto(
    esquerda: esquerda,
    topo: 0,
    direita: direita,
    base: 100,
    anguloX: 0,
    anguloY: 0,
    anguloZ: 0,
  );

  test('o rosto principal é o maior (o mais perto da câmera)', () {
    final frame = FrameDeRostos(
      larguraImagem: 480,
      alturaImagem: 640,
      rostos: [rosto(0, 50), rosto(100, 300), rosto(350, 400)],
    );

    expect(frame.principal?.esquerda, 100);
    expect(
      const FrameDeRostos(
        larguraImagem: 1,
        alturaImagem: 1,
        rostos: [],
      ).principal,
      isNull,
    );
  });

  group('ConversorDeCoordenadas', () {
    test('espelha o eixo X por padrão (câmera frontal)', () {
      const conversor = ConversorDeCoordenadas(
        larguraImagem: 100,
        alturaImagem: 100,
        larguraTela: 200,
        alturaTela: 200,
      );

      expect(conversor.paraTela(const Ponto(10, 20)), const Ponto(180, 40));
    });

    test('sem espelho, só escala e centraliza', () {
      const conversor = ConversorDeCoordenadas(
        larguraImagem: 480,
        alturaImagem: 640,
        larguraTela: 400,
        alturaTela: 900,
        espelhar: false,
      );
      final centro = conversor.paraTela(const Ponto(240, 320));

      expect(centro.x, closeTo(200, 1e-9));
      expect(centro.y, closeTo(450, 1e-9));
    });
  });
}
