import 'package:flutter/services.dart';

/// Ambiente do app, escolhido pelo flavor do build (`--flavor dev|prod`).
///
/// O Flutter publica o flavor na constante [appFlavor]. Sem flavor (testes,
/// por exemplo), o ambiente é [dev].
enum Ambiente {
  dev(nomeDoApp: 'Check-in DEV', mostrarFaixa: true),
  prod(nomeDoApp: 'Check-in facial', mostrarFaixa: false);

  const Ambiente({required this.nomeDoApp, required this.mostrarFaixa});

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
}
