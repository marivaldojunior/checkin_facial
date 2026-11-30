enum LadoCabeca { esquerda, direita }

/// Desafios da prova de vida. É uma `sealed class`: a máquina de estados da
/// Fase 2 precisa tratar todos os tipos.
sealed class Desafio {
  const Desafio();

  String get instrucao;
}

final class Piscar extends Desafio {
  const Piscar();

  @override
  String get instrucao => 'Pisque os olhos';
}

final class Sorrir extends Desafio {
  const Sorrir();

  @override
  String get instrucao => 'Sorria';
}

final class VirarCabeca extends Desafio {
  const VirarCabeca(this.lado);

  final LadoCabeca lado;

  @override
  String get instrucao => switch (lado) {
    LadoCabeca.esquerda => 'Vire a cabeça para a esquerda',
    LadoCabeca.direita => 'Vire a cabeça para a direita',
  };
}
