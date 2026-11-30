import 'dart:math' as math;

import 'embedding.dart';

/// O rosto cadastrado: **só** o embedding médio das amostras, sem imagem.
///
/// ## Média normalizada ou todas as amostras?
///
/// | Opção | Vantagem | Problema |
/// | --- | --- | --- |
/// | **Média normalizada (escolhida)** | 1 vetor só: o mínimo de dado biométrico (LGPD, art. 6º, III). A média tira o ruído de cada captura. | Perde a variação entre as amostras. |
/// | Todas as amostras (maior similaridade) | Aceita mais variação (luz, expressão). | Guarda 3 vetores. Uma amostra ruim pode aceitar sozinha uma pessoa parecida. |
///
/// Por que a média funciona: com a perda angular do ArcFace, os embeddings
/// de uma pessoa ficam em volta de um centro na esfera. O peso da classe no
/// treino é esse centro. A média normalizada das amostras é uma estimativa
/// dele (Deng et al., CVPR 2019, seção 2.1).
///
/// As 3 amostras vêm da mesma sessão (a mesma luz e o mesmo lugar). Elas
/// variam pouco, e a média não cobre outro ambiente. Por isso a calibração
/// do limiar usa fotos de ambientes diferentes (veja o ADR 0005).
final class Cadastro {
  Cadastro({
    required Embedding embedding,
    required this.amostras,
    required this.idDoModelo,
    required this.criadoEm,
    required this.consentimentoEm,
  }) : embedding = embedding.normalizado();

  /// A média das [amostras] **já normalizadas**, normalizada de novo.
  ///
  /// Normalizar antes da média dá o mesmo peso a cada amostra. Sem isso, a
  /// amostra com a maior norma puxa a média.
  factory Cadastro.dasAmostras(
    List<Embedding> amostras, {
    required String idDoModelo,
    required DateTime criadoEm,
    required DateTime consentimentoEm,
  }) {
    if (amostras.isEmpty) {
      throw ArgumentError('o cadastro precisa de pelo menos 1 amostra');
    }
    final dimensao = amostras.first.dimensao;
    if (amostras.any((a) => a.dimensao != dimensao)) {
      throw ArgumentError('as amostras têm tamanhos diferentes');
    }
    final soma = List<double>.filled(dimensao, 0);
    for (final amostra in amostras) {
      final unitaria = amostra.normalizado().valores;
      for (var i = 0; i < dimensao; i++) {
        soma[i] += unitaria[i];
      }
    }
    return Cadastro(
      embedding: Embedding(soma),
      amostras: amostras.length,
      idDoModelo: idDoModelo,
      criadoEm: criadoEm,
      consentimentoEm: consentimentoEm,
    );
  }

  /// Vetor de norma 1.
  final Embedding embedding;

  /// Quantas amostras formaram a média.
  final int amostras;

  /// O modelo que gerou o vetor (veja `GeradorDeEmbedding.idDoModelo`).
  final String idDoModelo;

  final DateTime criadoEm;

  /// Quando a pessoa aceitou o termo. A LGPD (art. 8º, § 2º) põe no
  /// controlador o ônus de provar o consentimento. A data fica junto do
  /// vetor e sai com ele quando a pessoa exclui o cadastro.
  final DateTime consentimentoEm;

  /// A menor similaridade entre 2 amostras. O fluxo recusa o cadastro com a
  /// consistência abaixo do mínimo: se 2 amostras da mesma sessão não se
  /// reconhecem, o check-in com uma delas também falharia. Isso pega um
  /// recorte ruim (olhos errados, por exemplo) antes de ele virar a média.
  static double consistencia(List<Embedding> amostras) {
    var menor = 1.0;
    for (var i = 0; i < amostras.length; i++) {
      for (var j = i + 1; j < amostras.length; j++) {
        menor = math.min(
          menor,
          similaridadeCosseno(amostras[i].valores, amostras[j].valores),
        );
      }
    }
    return menor;
  }

  /// Versão do formato gravado. Mude quando o formato mudar, e trate a
  /// versão antiga em [Cadastro.deJson].
  static const versaoDoFormato = 1;

  /// O formato gravado. Não tem imagem nem nome: só o vetor e os dados para
  /// usar o vetor (modelo, datas e versão).
  Map<String, Object?> paraJson() => {
    'versao': versaoDoFormato,
    'modelo': idDoModelo,
    'amostras': amostras,
    'criadoEm': criadoEm.toUtc().toIso8601String(),
    'consentimentoEm': consentimentoEm.toUtc().toIso8601String(),
    'embedding': embedding.valores,
  };

  /// Lança [CadastroIlegivel] se o formato estiver errado.
  factory Cadastro.deJson(Map<String, Object?> json) {
    try {
      final versao = json['versao'];
      if (versao != versaoDoFormato) {
        throw CadastroIlegivel('versão do formato desconhecida: $versao');
      }
      return Cadastro(
        embedding: Embedding([
          for (final v in json['embedding']! as List) (v as num).toDouble(),
        ]),
        amostras: json['amostras']! as int,
        idDoModelo: json['modelo']! as String,
        criadoEm: DateTime.parse(json['criadoEm']! as String),
        consentimentoEm: DateTime.parse(json['consentimentoEm']! as String),
      );
    } on CadastroIlegivel {
      rethrow;
    } on Object catch (erro) {
      throw CadastroIlegivel('$erro');
    }
  }
}

/// O cadastro gravado não pode ser lido (formato errado ou versão antiga).
final class CadastroIlegivel implements Exception {
  const CadastroIlegivel(this.detalhe);

  final String detalhe;

  @override
  String toString() => 'CadastroIlegivel($detalhe)';
}

/// Onde o cadastro fica. O app grava cifrado (`flutter_secure_storage`).
///
/// Um cadastro só: o app faz a comparação 1:1 (a pessoa do aparelho contra
/// ela mesma), e não 1:N (procurar a pessoa numa lista).
abstract interface class RepositorioDeCadastro {
  /// `null` quando não há cadastro. Lança [CadastroIlegivel] com um
  /// cadastro corrompido.
  Future<Cadastro?> ler();

  Future<void> salvar(Cadastro cadastro);

  /// Apaga o vetor e a data do consentimento.
  Future<void> excluir();
}

/// Implementação em memória para testes. Passa pelo JSON, como o app, para
/// os testes pegarem um erro do formato.
final class RepositorioDeCadastroFake implements RepositorioDeCadastro {
  RepositorioDeCadastroFake([Cadastro? inicial]) : _json = inicial?.paraJson();

  Map<String, Object?>? _json;

  /// Faz o [salvar] lançar o erro.
  Object? falhaAoSalvar;

  @override
  Future<Cadastro?> ler() async {
    final json = _json;
    return json == null ? null : Cadastro.deJson(json);
  }

  @override
  Future<void> salvar(Cadastro cadastro) async {
    if (falhaAoSalvar case final erro?) throw erro;
    _json = cadastro.paraJson();
  }

  @override
  Future<void> excluir() async => _json = null;
}
