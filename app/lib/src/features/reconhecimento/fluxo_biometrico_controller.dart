import 'dart:async';

import 'package:checkin_facial_core/checkin_facial_core.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../providers.dart';

/// O que a tela pede: um cadastro (com a data do consentimento) ou um
/// check-in.
///
/// A data do consentimento vai no próprio pedido. Assim não existe caminho
/// para abrir o cadastro sem passar pelo termo: sem a data, o pedido é de
/// check-in.
@immutable
final class PedidoDoFluxo {
  const PedidoDoFluxo.cadastro(DateTime this.consentimentoEm);

  const PedidoDoFluxo.checkin() : consentimentoEm = null;

  final DateTime? consentimentoEm;

  bool get cadastro => consentimentoEm != null;

  // Igualdade por valor: o `family` do Riverpod usa o pedido como chave.
  @override
  bool operator ==(Object other) =>
      other is PedidoDoFluxo && other.consentimentoEm == consentimentoEm;

  @override
  int get hashCode => consentimentoEm.hashCode;
}

/// Estado do fluxo da tela aberta. É `autoDispose`: ao sair da tela, o fluxo,
/// a inscrição nos frames e o timer são descartados, e o modelo fecha.
final fluxoBiometricoProvider = NotifierProvider.autoDispose
    .family<FluxoBiometricoController, EstadoDoFluxo, PedidoDoFluxo>(
      FluxoBiometricoController.new,
    );

/// Liga o `FluxoBiometrico` (Dart puro) aos frames, ao timer e aos
/// adaptadores (captura, modelo e armazenamento).
class FluxoBiometricoController extends Notifier<EstadoDoFluxo> {
  FluxoBiometricoController(this.pedido);

  final PedidoDoFluxo pedido;

  /// O mesmo intervalo da prova de vida.
  static const intervaloDoPrazo = Duration(milliseconds: 250);

  @override
  EstadoDoFluxo build() {
    final gerador = switch (ref.watch(modeloProvider).value) {
      ModeloPronto(:final gerador) => gerador,
      _ => null,
    };
    // A tela só cria este provider com o modelo pronto. O caso abaixo
    // existe para o estado nunca ficar sem sentido.
    if (gerador == null) {
      return pedido.cadastro
          ? const FluxoFalhou(MotivoDaFalha.falhaNoModelo)
          : const FluxoComparado(
              ComparacaoIndisponivel(MotivoDaIndisponibilidade.modeloAusente),
            );
    }

    final limites = ref.watch(limitesDeQualidadeProvider);
    final relogio = ref.watch(relogioProvider);
    // Uma prova e um avaliador novos a cada fluxo: nada da tentativa
    // anterior conta para a próxima.
    final prova = ProvaDeVida(
      random: ref.watch(geradorAleatorioProvider),
      relogio: relogio,
      qualidade: AvaliadorDeQualidade(limites: limites),
    );
    final capturador = ref.watch(capturadorDeRostoProvider);
    final repositorio = ref.watch(repositorioDeCadastroProvider);
    final fluxo = switch (pedido.consentimentoEm) {
      final DateTime consentimentoEm => FluxoBiometrico.cadastro(
        prova: prova,
        capturador: capturador,
        gerador: gerador,
        repositorio: repositorio,
        consentimentoEm: consentimentoEm,
        limites: limites,
        relogio: relogio,
      ),
      null => FluxoBiometrico.checkin(
        prova: prova,
        capturador: capturador,
        gerador: gerador,
        repositorio: repositorio,
        comparador: ComparadorDeRostos(limiar: ref.watch(limiarProvider)),
        limites: limites,
        relogio: relogio,
      ),
    };

    final historico = ref.watch(repositorioDeHistoricoProvider);
    final guardarSimilaridade = ref.watch(ambienteProvider).mostrarDepuracao;
    var registrado = false;
    final mudancas = fluxo.mudancas.listen((estado) {
      state = estado;
      // A tela inicial mostra se existe cadastro.
      if (estado is FluxoCadastrado) ref.invalidate(cadastroProvider);
      // Fase 5: o estado final do check-in vai para o histórico, uma vez só
      // por tentativa. O cadastro não entra (`registroDoCheckin` devolve
      // `null` para ele, e o pedido de cadastro nem chega aqui).
      if (pedido.cadastro || registrado) return;
      final registro = registroDoCheckin(
        estado,
        agora: relogio(),
        guardarSimilaridade: guardarSimilaridade,
      );
      if (registro == null) return;
      registrado = true;
      // Sem `await`: o resultado aparece na tela na hora, e a escrita
      // acontece depois. Uma falha ao gravar não muda o resultado do
      // check-in, só não deixa o registro.
      unawaited(
        historico.adicionar(registro).catchError((Object erro) {
          debugPrint('Não foi possível gravar o histórico: $erro');
        }),
      );
    });
    final frames = ref
        .watch(fonteDeRostosProvider)
        .frames
        .listen(fluxo.processar);
    final timer = Timer.periodic(
      intervaloDoPrazo,
      (_) => fluxo.verificarPrazo(),
    );
    ref.onDispose(() {
      frames.cancel();
      timer.cancel();
      mudancas.cancel();
      // Descarta a resposta da captura ou do modelo que ainda vai chegar.
      unawaited(fluxo.encerrar());
    });
    return fluxo.estado;
  }

  /// Começa de novo, com uma prova nova.
  void reiniciar() => ref.invalidateSelf();
}
