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
}
