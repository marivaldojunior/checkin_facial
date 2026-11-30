import 'package:flutter/services.dart';

/// Ambiente do app, escolhido pelo flavor do build (`--flavor dev|prod`).
///
/// O Flutter publica o flavor na constante [appFlavor]. Sem flavor (testes,
/// por exemplo), o ambiente é [dev].
enum Ambiente {
  dev(nomeDoApp: 'Check-in DEV', mostrarFaixa: true, mostrarDepuracao: true),
  prod(
    nomeDoApp: 'Check-in facial',
    mostrarFaixa: false,
    mostrarDepuracao: false,
  );

  const Ambiente({
    required this.nomeDoApp,
    required this.mostrarFaixa,
    required this.mostrarDepuracao,
  });

  /// Ambiente do build atual.
  static Ambiente get atual => deFlavor(appFlavor);

  /// Um flavor desconhecido ou ausente vira [dev], para nunca ligar o
  /// comportamento de produção por engano.
  static Ambiente deFlavor(String? flavor) => switch (flavor) {
    'prod' => prod,
    _ => dev,
  };

  final String nomeDoApp;

  /// Mostra a faixa "DEV" no canto da tela.
  final bool mostrarFaixa;

  /// Liga o modo de depuração inteiro, nas 2 telas com câmera:
  ///
  /// - o painel com os números crus da qualidade (luz, fração do rosto,
  ///   ângulos, motivos e estabilidade) e da câmera (rotação, tamanhos,
  ///   escala e deslocamento);
  /// - a grade e os 4 cantos do buffer bruto sobre o preview;
  /// - o botão que alterna o preview entre FILL_CENTER e FIT_CENTER.
  ///
  /// É um flag só, e não 2 (qualidade e câmera): as 2 partes servem para a
  /// mesma tarefa, calibrar e conferir o app no aparelho, e nenhuma serve ao
  /// usuário final. Um segundo flag criaria combinações a testar sem ganho.
  /// Os números da qualidade também dependem da câmera: a fração do rosto
  /// usa o tamanho em pé, que vem da rotação do frame. Por isso ficam juntos.
  final bool mostrarDepuracao;
}
