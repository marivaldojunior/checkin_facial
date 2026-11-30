import 'dart:convert';

import '../prova_de_vida/prova_de_vida.dart';
import '../reconhecimento/comparacao.dart';
import '../reconhecimento/fluxo_biometrico.dart';

/// O resultado de uma tentativa de check-in, para o histórico.
enum ResultadoDoCheckin {
  /// A prova de vida passou, e o rosto é o do cadastro.
  aprovado('Check-in aprovado'),

  /// A prova de vida passou, mas o rosto ficou abaixo do limiar.
  rostoDiferente('Rosto diferente do cadastro'),

  /// A tentativa falhou antes da comparação: prova de vida, captura ou
  /// tempo.
  reprovado('Check-in reprovado'),

  /// O app não pôde comparar: sem cadastro, sem modelo ou cadastro de outro
  /// modelo.
  indisponivel('Comparação indisponível');

  const ResultadoDoCheckin(this.titulo);

  final String titulo;
}

/// Uma linha do histórico de check-ins.
///
/// Decisão (LGPD, minimização): o registro guarda **só** a data, o
/// resultado e o motivo. Ele não guarda a foto, o embedding nem o nome da
/// pessoa. A similaridade só entra quando o app pede ([registroDoCheckin]
/// com `guardarSimilaridade`), no flavor dev, para calibrar o limiar.
final class RegistroDeCheckin {
  const RegistroDeCheckin({
    required this.dataHora,
    required this.resultado,
    this.motivo,
    this.detalhe,
    this.similaridade,
  });

  /// Sempre em UTC. A tela converte para o fuso do aparelho.
  final DateTime dataHora;

  final ResultadoDoCheckin resultado;

  /// O nome do `MotivoDaFalha` ou do `MotivoDaIndisponibilidade`.
  final String? motivo;

  /// O nome do `MotivoReprovacao`, quando a prova de vida reprovou.
  final String? detalhe;

  final double? similaridade;

  /// Uma frase para a tela. Um motivo desconhecido (gravado por uma versão
  /// mais nova do app, por exemplo) não quebra a tela: ela mostra só o
  /// título.
  String? get descricao {
    if (detalhe case final nome?) {
      for (final m in MotivoReprovacao.values) {
        if (m.name == nome) return m.descricao;
      }
    }
    final nome = motivo;
    if (nome == null) return null;
    for (final m in MotivoDaFalha.values) {
      if (m.name == nome) return m.mensagem;
    }
    for (final m in MotivoDaIndisponibilidade.values) {
      if (m.name == nome) return m.mensagem;
    }
    return null;
  }

  @override
  bool operator ==(Object other) =>
      other is RegistroDeCheckin &&
      other.dataHora == dataHora &&
      other.resultado == resultado &&
      other.motivo == motivo &&
      other.detalhe == detalhe &&
      other.similaridade == similaridade;

  @override
  int get hashCode =>
      Object.hash(dataHora, resultado, motivo, detalhe, similaridade);

  @override
  String toString() => 'RegistroDeCheckin($dataHora, ${resultado.name})';
}

/// O registro de um estado final do check-in, ou `null` para os outros
/// estados.
///
/// Só os estados finais viram registro: `FluxoComparado` e `FluxoFalhou`.
/// Uma tentativa que a pessoa abandona no meio (sai da tela) não é um
/// check-in e não entra no histórico.
///
/// O fluxo de cadastro também não entra: o histórico é de check-ins.
RegistroDeCheckin? registroDoCheckin(
  EstadoDoFluxo estado, {
  required DateTime agora,
  bool guardarSimilaridade = false,
}) {
  final quando = agora.toUtc();
  double? similaridade(double valor) => guardarSimilaridade ? valor : null;
  return switch (estado) {
    FluxoComparado(resultado: MesmaPessoa(similaridade: final s)) =>
      RegistroDeCheckin(
        dataHora: quando,
        resultado: ResultadoDoCheckin.aprovado,
        similaridade: similaridade(s),
      ),
    FluxoComparado(resultado: OutraPessoa(similaridade: final s)) =>
      RegistroDeCheckin(
        dataHora: quando,
        resultado: ResultadoDoCheckin.rostoDiferente,
        similaridade: similaridade(s),
      ),
    FluxoComparado(resultado: ComparacaoIndisponivel(:final motivo)) =>
      RegistroDeCheckin(
        dataHora: quando,
        resultado: ResultadoDoCheckin.indisponivel,
        motivo: motivo.name,
      ),
    FluxoFalhou(:final motivo, :final reprovacao) => RegistroDeCheckin(
      dataHora: quando,
      resultado: ResultadoDoCheckin.reprovado,
      motivo: motivo.name,
      detalhe: reprovacao?.name,
    ),
    FluxoNaProvaDeVida() ||
    FluxoPosicionando() ||
    FluxoCapturando() ||
    FluxoCadastrado() => null,
  };
}

/// Quanto tempo e quantos registros o histórico guarda.
///
/// Decisão (LGPD, art. 6º, III, necessidade, e art. 15, término do
/// tratamento): o histórico não cresce para sempre. Os registros mais velhos
/// que [dias] saem, e o histórico guarda no máximo [maximo] registros. Os
/// valores padrão são um exemplo para estudo: num produto real, quem define
/// o prazo é a regra de negócio (por exemplo, o tempo de guarda do ponto).
final class PoliticaDeRetencao {
  const PoliticaDeRetencao({this.dias = 90, this.maximo = 1000})
    : assert(dias > 0 && maximo > 0);

  final int dias;
  final int maximo;

  /// Os registros que ficam, do mais recente para o mais antigo.
  List<RegistroDeCheckin> aplicar(
    Iterable<RegistroDeCheckin> registros, {
    required DateTime agora,
  }) {
    final limite = agora.toUtc().subtract(Duration(days: dias));
    final ficam = registros.where((r) => !r.dataHora.isBefore(limite)).toList()
      ..sort((a, b) => b.dataHora.compareTo(a.dataHora));
    return ficam.length > maximo ? ficam.sublist(0, maximo) : ficam;
  }
}

/// Os números do topo da tela de histórico.
final class ResumoDoHistorico {
  const ResumoDoHistorico({
    required this.total,
    required this.aprovados,
    required this.naoAprovados,
  });

  factory ResumoDoHistorico.de(Iterable<RegistroDeCheckin> registros) {
    final total = registros.length;
    final aprovados = registros
        .where((r) => r.resultado == ResultadoDoCheckin.aprovado)
        .length;
    return ResumoDoHistorico(
      total: total,
      aprovados: aprovados,
      naoAprovados: total - aprovados,
    );
  }

  final int total;
  final int aprovados;
  final int naoAprovados;
}

/// Versão do formato JSON do histórico.
///
/// O mesmo padrão do formato da conferência do App 5: o arquivo leva o
/// número da versão, o leitor ignora campos novos e recusa uma versão maior.
const versaoDoHistorico = 1;

/// O histórico em texto JSON, para o arquivo.
String codificarHistorico(Iterable<RegistroDeCheckin> registros) => jsonEncode({
  'formato': versaoDoHistorico,
  'registros': [
    for (final r in registros)
      {
        'dataHora': r.dataHora.toUtc().toIso8601String(),
        // `name` do enum: renomear um valor muda o arquivo. Um nome
        // desconhecido na leitura descarta só aquele registro.
        'resultado': r.resultado.name,
        'motivo': ?r.motivo,
        'detalhe': ?r.detalhe,
        'similaridade': ?r.similaridade,
      },
  ],
});

/// O arquivo tem uma versão do formato mais nova que este código.
final class HistoricoDeVersaoNova implements Exception {
  const HistoricoDeVersaoNova(this.versao);

  final Object? versao;

  @override
  String toString() => 'HistoricoDeVersaoNova($versao)';
}

/// Lê o texto do arquivo.
///
/// - Um texto que não é JSON, ou sem a lista `registros`, lança
///   [FormatException].
/// - Uma versão mais nova lança [HistoricoDeVersaoNova]: o app não regrava
///   (e não apaga) um arquivo que não entende.
/// - Um registro inválido é descartado, e os outros ficam.
List<RegistroDeCheckin> decodificarHistorico(String texto) {
  final json = jsonDecode(texto);
  if (json is! Map<String, Object?>) {
    throw const FormatException('O histórico não é um objeto JSON.');
  }
  final versao = json['formato'];
  if (versao is! int || versao < 1) {
    throw const FormatException('O histórico não tem o campo "formato".');
  }
  if (versao > versaoDoHistorico) throw HistoricoDeVersaoNova(versao);
  final lista = json['registros'];
  if (lista is! List<Object?>) {
    throw const FormatException('O histórico não tem a lista "registros".');
  }
  return [for (final item in lista) ?_registro(item)];
}

RegistroDeCheckin? _registro(Object? item) {
  if (item is! Map<String, Object?>) return null;
  final data = switch (item['dataHora']) {
    final String texto => DateTime.tryParse(texto)?.toUtc(),
    _ => null,
  };
  final resultado = ResultadoDoCheckin.values
      .where((r) => r.name == item['resultado'])
      .firstOrNull;
  if (data == null || resultado == null) return null;
  final similaridade = item['similaridade'];
  return RegistroDeCheckin(
    dataHora: data,
    resultado: resultado,
    motivo: item['motivo'] is String ? item['motivo']! as String : null,
    detalhe: item['detalhe'] is String ? item['detalhe']! as String : null,
    similaridade: similaridade is num ? similaridade.toDouble() : null,
  );
}

/// Onde o histórico fica guardado.
abstract interface class RepositorioDeHistorico {
  /// Do mais recente para o mais antigo.
  Future<List<RegistroDeCheckin>> listar();

  /// Adiciona o registro e aplica a política de retenção.
  Future<void> adicionar(RegistroDeCheckin registro);

  Future<void> apagarTudo();
}

/// Repositório em memória, para os testes.
final class RepositorioDeHistoricoFake implements RepositorioDeHistorico {
  RepositorioDeHistoricoFake({
    this.politica = const PoliticaDeRetencao(),
    DateTime Function()? relogio,
  }) : _relogio = relogio ?? DateTime.now;

  final PoliticaDeRetencao politica;
  final DateTime Function() _relogio;
  var _registros = <RegistroDeCheckin>[];

  @override
  Future<List<RegistroDeCheckin>> listar() async =>
      List.unmodifiable(_registros);

  @override
  Future<void> adicionar(RegistroDeCheckin registro) async {
    _registros = politica.aplicar([..._registros, registro], agora: _relogio());
  }

  @override
  Future<void> apagarTudo() async => _registros = [];
}
