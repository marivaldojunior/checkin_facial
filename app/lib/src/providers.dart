import 'dart:async';
import 'dart:math';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:checkin_facial_core/checkin_facial_core.dart';

import 'ambiente.dart';
import 'infra/controle_da_camera_nativo.dart';
import 'infra/fonte_de_rostos_nativa.dart';
import 'infra/fonte_permissao_camera_nativa.dart';

/// Ambiente do build (flavor). Nos testes, troque com `overrideWithValue`.
final ambienteProvider = Provider<Ambiente>((ref) => Ambiente.atual);

/// Fonte da permissão de câmera. Nos testes, use a `FontePermissaoCameraFake`.
final fontePermissaoCameraProvider = Provider<FontePermissaoCamera>(
  (ref) => FontePermissaoCameraNativa(),
);

/// Estado atual da permissão de câmera.
final permissaoCameraProvider = FutureProvider<PermissaoCamera>(
  (ref) => ref.watch(fontePermissaoCameraProvider).status(),
);

/// Fonte dos rostos detectados. Nos testes, use a `FonteDeRostosFake`.
final fonteDeRostosProvider = Provider<FonteDeRostos>(
  (ref) => FonteDeRostosNativa(),
);

/// Último frame analisado (o `StreamProvider` guarda só o mais recente).
final frameDeRostosProvider = StreamProvider<FrameDeRostos>(
  (ref) => ref.watch(fonteDeRostosProvider).frames,
);

/// Comandos para a câmera nativa (lente e modo do preview). Nos testes, use o
/// `ControleDaCameraFake`.
final controleDaCameraProvider = Provider<ControleDaCamera>(
  (ref) => ControleDaCameraNativo(),
);

/// Relógio da prova de vida. Nos testes, troque por um relógio manual.
final relogioProvider = Provider<DateTime Function()>((ref) => DateTime.now);

/// Gerador da ordem dos desafios. Nos testes, troque por `Random(semente)`.
///
/// O padrão é o `Random.secure()`: um gerador previsível permite descobrir a
/// ordem dos desafios antes e preparar um vídeo.
final geradorAleatorioProvider = Provider<Random>((ref) => Random.secure());

/// Limites da qualidade da captura (Fase 3). O padrão vem do `_core`. Para
/// calibrar no aparelho, troque aqui ou com `overrideWithValue` nos testes.
final limitesDeQualidadeProvider = Provider<LimitesDeQualidade>(
  (ref) => const LimitesDeQualidade(),
);

/// Estado da prova de vida da tela aberta.
///
/// É `autoDispose`: ao sair da tela, o provider descarta a prova, a
/// inscrição nos frames e o timer. A próxima visita começa do zero.
final provaDeVidaProvider =
    NotifierProvider.autoDispose<ProvaDeVidaController, EstadoProvaDeVida>(
      ProvaDeVidaController.new,
    );

/// Liga a [ProvaDeVida] (Dart puro) aos frames da câmera e a um timer.
class ProvaDeVidaController extends Notifier<EstadoProvaDeVida> {
  /// Intervalo do timer do prazo. 250 ms deixa a contagem da tela fluida e
  /// custa pouco: a conta é só uma comparação de datas.
  static const intervaloDoPrazo = Duration(milliseconds: 250);

  late ProvaDeVida _prova;

  @override
  EstadoProvaDeVida build() {
    _prova = ProvaDeVida(
      random: ref.watch(geradorAleatorioProvider),
      relogio: ref.watch(relogioProvider),
      // Um avaliador novo a cada prova: a estabilidade da prova anterior não
      // pode aprovar o início da próxima.
      qualidade: AvaliadorDeQualidade(
        limites: ref.watch(limitesDeQualidadeProvider),
      ),
    );
    final inscricao = ref
        .watch(fonteDeRostosProvider)
        .frames
        .listen((frame) => state = _prova.processar(frame));
    // O timer existe porque o prazo precisa vencer mesmo sem frames (a
    // câmera pausada, por exemplo). Sem ele, a prova esperaria para sempre.
    // Ele também conta o limite de pausa da qualidade.
    final timer = Timer.periodic(
      intervaloDoPrazo,
      (_) => state = _prova.verificarPrazo(),
    );
    ref.onDispose(() {
      inscricao.cancel();
      timer.cancel();
    });
    return _prova.estado;
  }

  /// Começa uma prova nova, com um sorteio novo. O `invalidateSelf` roda o
  /// `build` de novo e o `onDispose` cancela a inscrição e o timer antigos.
  void reiniciar() => ref.invalidateSelf();
}
