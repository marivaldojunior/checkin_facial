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
      larguraBruta: 480,
      alturaBruta: 640,
      rostos: [rosto(0, 50), rosto(100, 300), rosto(350, 400)],
    );

    expect(frame.principal?.esquerda, 100);
    expect(
      const FrameDeRostos(
        larguraBruta: 1,
        alturaBruta: 1,
        rostos: [],
      ).principal,
      isNull,
    );
  });

  test('a caixa do rosto vira um Retangulo com posição e tamanho', () {
    expect(rosto(100, 300).caixa, const Retangulo(100, 0, 200, 100));
  });

  test('o frame usa a câmera frontal quando a lente não é informada', () {
    const frame = FrameDeRostos(larguraBruta: 1, alturaBruta: 1, rostos: []);

    expect(frame.lente, LenteDaCamera.frontal);
    expect(frame.rotacao, RotacaoDaImagem.graus0);
  });

  group('tamanho em pé do FrameDeRostos', () {
    const casos = {
      RotacaoDaImagem.graus0: (1280.0, 960.0),
      RotacaoDaImagem.graus90: (960.0, 1280.0),
      RotacaoDaImagem.graus180: (1280.0, 960.0),
      RotacaoDaImagem.graus270: (960.0, 1280.0),
    };
    for (final MapEntry(key: rotacao, value: (largura, altura))
        in casos.entries) {
      test('em ${rotacao.graus}° o tamanho em pé é $largura x $altura', () {
        final frame = FrameDeRostos(
          larguraBruta: 1280,
          alturaBruta: 960,
          rotacao: rotacao,
          rostos: const [],
        );

        expect(frame.larguraEmPe, largura);
        expect(frame.alturaEmPe, altura);
      });
    }
  });
}
