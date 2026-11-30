import 'package:checkin_facial_core/checkin_facial_core.dart';
import 'package:test/test.dart';

void main() {
  group('similaridadeCosseno', () {
    test('vetores iguais têm similaridade 1', () {
      expect(similaridadeCosseno([1, 2, 3], [1, 2, 3]), closeTo(1, 1e-9));
    });

    test('vetores ortogonais têm similaridade 0', () {
      expect(similaridadeCosseno([1, 0], [0, 1]), closeTo(0, 1e-9));
    });

    test('a escala do vetor não muda a similaridade', () {
      expect(similaridadeCosseno([1, 2], [10, 20]), closeTo(1, 1e-9));
    });

    test('recusa tamanhos diferentes e norma zero', () {
      expect(() => similaridadeCosseno([1], [1, 2]), throwsArgumentError);
      expect(() => similaridadeCosseno([0, 0], [1, 2]), throwsArgumentError);
    });
  });

  test('cada desafio tem uma instrução', () {
    const desafios = <Desafio>[
      Piscar(),
      Sorrir(),
      VirarCabeca(LadoCabeca.esquerda),
    ];

    expect(desafios.map((d) => d.instrucao), [
      'Pisque os olhos',
      'Sorria',
      'Vire a cabeça para a esquerda',
    ]);
  });

  group('geometria e controle da câmera', () {
    test('escalar multiplica posição e tamanho pelos fatores', () {
      const original = Retangulo(10, 20, 100, 50);

      expect(original.escalar(2, 0.5), const Retangulo(20, 10, 200, 25));
    });

    test('direita e base somam posição e tamanho', () {
      const r = Retangulo(10, 20, 100, 50);

      expect(r.direita, 110);
      expect(r.base, 70);
    });

    test('entre monta o mesmo retângulo com os cantos em qualquer ordem', () {
      const esperado = Retangulo(10, 20, 30, 40);

      expect(
        Retangulo.entre(const Ponto(10, 20), const Ponto(40, 60)),
        esperado,
      );
      expect(
        Retangulo.entre(const Ponto(40, 60), const Ponto(10, 20)),
        esperado,
      );
      expect(
        Retangulo.entre(const Ponto(40, 20), const Ponto(10, 60)),
        esperado,
      );
    });

    group('sobrepoe', () {
      const tela = Retangulo(0, 0, 100, 100);

      test('uma caixa dentro ou cortada pela borda aparece', () {
        expect(const Retangulo(10, 10, 5, 5).sobrepoe(tela), isTrue);
        expect(const Retangulo(-5, 10, 10, 5).sobrepoe(tela), isTrue);
      });

      test('uma caixa fora ou só encostada na borda não aparece', () {
        expect(const Retangulo(-20, 10, 10, 5).sobrepoe(tela), isFalse);
        expect(const Retangulo(-10, 10, 10, 5).sobrepoe(tela), isFalse);
        expect(const Retangulo(100, 10, 10, 5).sobrepoe(tela), isFalse);
      });
    });

    test('o controle fake guarda os comandos na ordem', () async {
      final controle = ControleDaCameraFake();

      await controle.usarLente(LenteDaCamera.frontal);
      await controle.usarModoDeEscala(ModoDeEscala.ajustarCentro);

      expect(controle.lentes, [LenteDaCamera.frontal]);
      expect(controle.modos, [ModoDeEscala.ajustarCentro]);
    });
  });
}
