import 'dart:async';
import 'dart:io';

import 'package:checkin_facial_core/checkin_facial_core.dart';
import 'package:path_provider/path_provider.dart';

/// O histórico de check-ins num arquivo JSON, na pasta privada do app.
///
/// Decisão (veja o ADR 0006): um arquivo, e não um banco (Drift/SQLite).
/// - O volume é pequeno: alguns check-ins por dia, no máximo 1.000 linhas
///   pela [PoliticaDeRetencao].
/// - As consultas são simples: listar tudo e apagar tudo.
/// - O App 1 e o App 5 já estudam o Drift. Aqui o ponto de estudo é a
///   escrita segura de um arquivo.
///
/// O arquivo não é cifrado. Ele não tem dado biométrico (o embedding fica no
/// Keystore, ADR 0005): só a data e o resultado. A pasta é privada do app, e
/// o backup do Android está desligado (`allowBackup="false"`).
final class RepositorioDeHistoricoEmArquivo implements RepositorioDeHistorico {
  RepositorioDeHistoricoEmArquivo({
    Future<Directory> Function()? pasta,
    this.politica = const PoliticaDeRetencao(),
    DateTime Function()? relogio,
  }) : _pasta = pasta ?? getApplicationSupportDirectory,
       _relogio = relogio ?? DateTime.now;

  static const nomeDoArquivo = 'historico_de_checkins.json';

  // `getApplicationSupportDirectory` é a pasta `files` do app no Android:
  // privada e fora do que o usuário vê. A pasta de documentos não serve
  // para dados internos do app.
  final Future<Directory> Function() _pasta;
  final PoliticaDeRetencao politica;
  final DateTime Function() _relogio;

  /// A fila das operações. Cada operação espera a anterior terminar.
  ///
  /// Armadilha: 2 `adicionar` quase juntos leem o mesmo arquivo, e a escrita
  /// do segundo apagaria o registro do primeiro. A fila põe as operações em
  /// ordem, sem um pacote de mutex.
  Future<void> _fila = Future.value();

  Future<T> _emOrdem<T>(Future<T> Function() operacao) {
    final resultado = _fila.then((_) => operacao());
    // A fila continua mesmo quando uma operação falha.
    _fila = resultado.then<void>((_) {}, onError: (_) {});
    return resultado;
  }

  Future<File> _arquivo() async =>
      File('${(await _pasta()).path}${Platform.pathSeparator}$nomeDoArquivo');

  Future<List<RegistroDeCheckin>> _ler() async {
    final arquivo = await _arquivo();
    if (!await arquivo.exists()) return [];
    try {
      return decodificarHistorico(await arquivo.readAsString());
    } on FormatException {
      // Um arquivo corrompido (por exemplo, o app morreu no meio de uma
      // escrita de uma versão antiga sem a escrita atômica) não pode travar
      // o check-in. O histórico recomeça vazio.
      return [];
    }
    // `HistoricoDeVersaoNova` não é tratada aqui: ela sobe para a tela, e o
    // app não regrava um arquivo que não entende.
  }

  /// Escrita atômica: grava um arquivo temporário e troca o nome.
  ///
  /// O `rename` na mesma pasta é atômico no Linux (e no Android). Se o app
  /// morrer no meio, fica o arquivo antigo inteiro ou o novo inteiro, e
  /// nunca um JSON cortado pela metade.
  Future<void> _gravar(List<RegistroDeCheckin> registros) async {
    final arquivo = await _arquivo();
    final temporario = File('${arquivo.path}.tmp');
    await temporario.writeAsString(codificarHistorico(registros), flush: true);
    await temporario.rename(arquivo.path);
  }

  @override
  Future<List<RegistroDeCheckin>> listar() => _emOrdem(() async {
    // A política também vale na leitura: um registro velho sai da tela mesmo
    // sem um check-in novo para regravar o arquivo.
    return politica.aplicar(await _ler(), agora: _relogio());
  });

  @override
  Future<void> adicionar(RegistroDeCheckin registro) => _emOrdem(() async {
    final registros = await _ler();
    await _gravar(
      politica.aplicar([...registros, registro], agora: _relogio()),
    );
  });

  @override
  Future<void> apagarTudo() => _emOrdem(() async {
    final arquivo = await _arquivo();
    if (await arquivo.exists()) await arquivo.delete();
  });
}
