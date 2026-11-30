import 'package:checkin_facial_core/checkin_facial_core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../providers.dart';

/// A lente do app. O check-in é uma selfie, e a lente não muda: o app não
/// tem botão de troca. O espelho do desenho **não** usa esta constante: ele
/// usa a lente de cada frame (`ConversorDeCoordenadas.paraFrame`).
const lenteDoApp = LenteDaCamera.frontal;

/// Guarda o modo do preview e manda as mudanças para a câmera nativa.
///
/// Diferente do App 2, o estado é só o modo: a lente é fixa e a depuração
/// segue o flavor (`Ambiente.mostrarDepuracao`), sem um botão próprio.
class ModoDeEscalaNotifier extends Notifier<ModoDeEscala> {
  /// FILL_CENTER é o padrão: sem faixas pretas, como uma câmera comum.
  @override
  ModoDeEscala build() => ModoDeEscala.preencherCentro;

  ControleDaCamera get _controle => ref.read(controleDaCameraProvider);

  /// Manda a lente e o modo atuais para o nativo. O Kotlin guarda os 2
  /// entre as telas, mas um hot restart zera só o Dart. A tela chama este
  /// método ao abrir, para os 2 lados começarem iguais.
  Future<void> sincronizar() async {
    await _controle.usarLente(lenteDoApp);
    await _controle.usarModoDeEscala(state);
  }

  /// O estado muda antes do comando nativo terminar: o botão responde na
  /// hora, e o preview troca de modo logo depois.
  Future<void> alternar() {
    state = state == ModoDeEscala.preencherCentro
        ? ModoDeEscala.ajustarCentro
        : ModoDeEscala.preencherCentro;
    return _controle.usarModoDeEscala(state);
  }
}

/// Sem `autoDispose`: a escolha continua ao sair e voltar para a tela, igual
/// ao estado que o Kotlin guarda. O pintor precisa usar este mesmo valor,
/// porque o preview não informa o próprio modo.
final modoDeEscalaProvider =
    NotifierProvider<ModoDeEscalaNotifier, ModoDeEscala>(
      ModoDeEscalaNotifier.new,
    );

/// Botão da barra que alterna entre FILL_CENTER e FIT_CENTER.
///
/// Só aparece no modo de depuração. Em FIT_CENTER, a pessoa que testa vê a
/// imagem inteira que o ML Kit analisa, e confere se a grade coincide com a
/// borda do preview.
class BotaoDoModoDeEscala extends ConsumerWidget {
  const BotaoDoModoDeEscala({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final preencher =
        ref.watch(modoDeEscalaProvider) == ModoDeEscala.preencherCentro;
    return IconButton(
      tooltip: preencher
          ? 'Mostrar a imagem inteira (FIT_CENTER)'
          : 'Preencher a tela (FILL_CENTER)',
      icon: Icon(preencher ? Icons.fit_screen_outlined : Icons.fullscreen),
      onPressed: ref.read(modoDeEscalaProvider.notifier).alternar,
    );
  }
}
