import 'dart:math' as math;

/// Similaridade de cosseno entre dois embeddings de rosto: 1 = mesma direção,
/// 0 = sem relação. O limiar de aceitação é calibrado na Fase 4.
double similaridadeCosseno(List<double> a, List<double> b) {
  if (a.isEmpty || a.length != b.length) {
    throw ArgumentError('os embeddings precisam ter o mesmo tamanho (> 0)');
  }
  var produto = 0.0;
  var normaA = 0.0;
  var normaB = 0.0;
  for (var i = 0; i < a.length; i++) {
    produto += a[i] * b[i];
    normaA += a[i] * a[i];
    normaB += b[i] * b[i];
  }
  if (normaA == 0 || normaB == 0) {
    throw ArgumentError('um embedding com norma zero não tem direção');
  }
  return produto / (math.sqrt(normaA) * math.sqrt(normaB));
}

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
