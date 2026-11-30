import 'package:flutter_test/flutter_test.dart';
import 'package:checkin_facial_app/src/ambiente.dart';

void main() {
  test('"prod" liga o ambiente de produção', () {
    expect(Ambiente.deFlavor('prod'), Ambiente.prod);
  });

  test('"dev", flavor ausente ou desconhecido viram dev', () {
    expect(Ambiente.deFlavor('dev'), Ambiente.dev);
    expect(Ambiente.deFlavor(null), Ambiente.dev);
    expect(Ambiente.deFlavor('staging'), Ambiente.dev);
  });

  test('só o dev mostra a faixa', () {
    expect(Ambiente.dev.mostrarFaixa, isTrue);
    expect(Ambiente.prod.mostrarFaixa, isFalse);
  });

  test('só o dev mostra a depuração (qualidade e câmera)', () {
    expect(Ambiente.dev.mostrarDepuracao, isTrue);
    expect(Ambiente.prod.mostrarDepuracao, isFalse);
  });
}
