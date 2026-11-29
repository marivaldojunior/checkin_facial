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

  /// Mostra os números crus (luminância, ângulos, fração do rosto) na prova
  /// de vida. Servem para calibrar os limites no aparelho, e não para o
  /// usuário final: por isso ficam só no `dev`.
  final bool mostrarDepuracao;
}
