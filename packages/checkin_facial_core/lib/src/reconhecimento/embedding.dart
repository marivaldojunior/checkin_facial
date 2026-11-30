import 'dart:math' as math;

/// Vetor que o modelo de reconhecimento gera para um rosto (o embedding).
///
/// O vetor é só um conjunto de números. Ele não permite refazer a foto, mas
/// continua a ser um dado biométrico na LGPD (art. 5º, II): ele identifica a
/// pessoa. Por isso o app guarda o vetor cifrado (veja o ADR 0005).
final class Embedding {
  Embedding(Iterable<double> valores) : valores = List.unmodifiable(valores) {
    if (this.valores.isEmpty) {
      throw ArgumentError.value(valores, 'valores', 'o embedding está vazio');
    }
  }

  final List<double> valores;

  int get dimensao => valores.length;

  /// Norma L2 (o comprimento do vetor).
  double get norma => normaL2(valores);

  /// O mesmo vetor com norma 1.
  ///
  /// Por que normalizar: os modelos treinados com perda angular (ArcFace,
  /// CosFace, e o MobileFaceNet treinado com elas) guardam a identidade na
  /// **direção** do vetor. A norma varia com a qualidade da imagem e não
  /// diz quem é a pessoa. Com norma 1, a similaridade de cosseno vira um
  /// produto escalar, e a média das amostras do cadastro não fica puxada
  /// pela amostra com a maior norma.
  ///
  /// Fonte: Deng et al., "ArcFace: Additive Angular Margin Loss for Deep
  /// Face Recognition", CVPR 2019 (arXiv:1801.07698), seção 2.1.
  Embedding normalizado() => Embedding(normalizarL2(valores));

  @override
  String toString() => 'Embedding($dimensao)';
}

/// Norma L2 de um vetor.
double normaL2(List<double> v) {
  var soma = 0.0;
  for (final x in v) {
    soma += x * x;
  }
  return math.sqrt(soma);
}

/// Divide cada valor pela norma L2. Lança [ArgumentError] com a norma zero:
/// um vetor nulo não tem direção, e isso indica uma falha do modelo.
List<double> normalizarL2(List<double> v) {
  final norma = normaL2(v);
  if (norma == 0 || norma.isNaN) {
    throw ArgumentError('um embedding com norma zero não tem direção');
  }
  return [for (final x in v) x / norma];
}

/// Similaridade de cosseno entre 2 embeddings: 1 = mesma direção, 0 = sem
/// relação, -1 = direções opostas.
///
/// A **distância** de cosseno é `1 - similaridade`. O app compara pela
/// similaridade, porque "maior é mais parecido" é mais fácil de ler na
/// tela de depuração. Com vetores de norma 1, as 3 medidas comuns são
/// equivalentes:
///
/// ```text
///  distância de cosseno = 1 - s
///  distância euclidiana² = 2 - 2s
/// ```
///
/// Assim, o limiar de 0,5 de similaridade é o mesmo que uma distância
/// euclidiana de 1,0 nos vetores normalizados.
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
