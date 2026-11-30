import 'dart:async';
import 'dart:math';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:checkin_facial_core/checkin_facial_core.dart';

import 'ambiente.dart';
import 'infra/capturador_de_rosto_nativo.dart';
import 'infra/controle_da_camera_nativo.dart';
import 'infra/fonte_de_rostos_nativa.dart';
import 'infra/fonte_permissao_camera_nativa.dart';
import 'infra/gerador_de_embedding_tflite.dart';
import 'infra/repositorio_de_cadastro_seguro.dart';
import 'infra/repositorio_de_historico_em_arquivo.dart';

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

// ---------------------------------------------------------------------------
// Fase 4: reconhecimento.
// ---------------------------------------------------------------------------

/// Pede o recorte do rosto ao nativo. Nos testes, use o
/// `CapturadorDeRostoFake`.
final capturadorDeRostoProvider = Provider<CapturadorDeRosto>(
  (ref) => CapturadorDeRostoNativo(),
);

/// Onde o cadastro fica (cifrado). Nos testes, use o
/// `RepositorioDeCadastroFake`.
final repositorioDeCadastroProvider = Provider<RepositorioDeCadastro>(
  (ref) => RepositorioDeCadastroSeguro(),
);

/// O cadastro atual, ou `null`. Invalide depois de cadastrar ou excluir.
final cadastroProvider = FutureProvider<Cadastro?>(
  (ref) => ref.watch(repositorioDeCadastroProvider).ler(),
);

/// Limiar da comparação. Para calibrar, troque aqui (veja o ADR 0005).
final limiarProvider = Provider<double>(
  (ref) => ComparadorDeRostos.limiarPadrao,
);

/// `true` se o arquivo do modelo está no pacote do app.
///
/// A tela inicial usa esta consulta leve (a lista de assets), e não o
/// [modeloProvider]: abrir o modelo cria o isolate e ocupa memória, e a tela
/// inicial fica aberta o tempo todo.
final modeloPresenteProvider = FutureProvider<bool>((ref) async {
  final manifesto = await AssetManifest.loadFromAssetBundle(rootBundle);
  return manifesto.listAssets().contains(
    GeradorDeEmbeddingTflite.caminhoPadrao,
  );
});

/// O modelo aberto, com o isolate. Nos testes, troque por um
/// `ModeloPronto(GeradorDeEmbeddingFake())`.
///
/// É `autoDispose`: ao sair da tela do cadastro ou do check-in, o isolate
/// fecha e a memória do modelo volta.
final modeloProvider = FutureProvider.autoDispose<DisponibilidadeDoModelo>((
  ref,
) async {
  final disponibilidade = await GeradorDeEmbeddingTflite.carregar();
  if (disponibilidade case ModeloPronto(:final gerador)) {
    // Armadilha do `autoDispose` com `async`: a pessoa pode sair da tela
    // antes de o modelo abrir. Aí o provider já foi descartado, o
    // `onDispose` não roda mais, e o isolate ficaria aberto para sempre.
    if (!ref.mounted) {
      await gerador.fechar();
    } else {
      ref.onDispose(gerador.fechar);
    }
  }
  return disponibilidade;
});

// ---------------------------------------------------------------------------
// Fase 5: histórico dos check-ins.
// ---------------------------------------------------------------------------

/// Uma instância só no app: a fila de escrita do repositório (veja
/// `RepositorioDeHistoricoEmArquivo`) só põe em ordem as operações da mesma
/// instância.
final repositorioDeHistoricoProvider = Provider<RepositorioDeHistorico>(
  (ref) => RepositorioDeHistoricoEmArquivo(relogio: ref.watch(relogioProvider)),
);

/// `autoDispose`: a tela de histórico lê o arquivo de novo a cada abertura e
/// mostra os check-ins feitos desde a última vez.
final historicoProvider = FutureProvider.autoDispose<List<RegistroDeCheckin>>(
  (ref) => ref.watch(repositorioDeHistoricoProvider).listar(),
  // Um erro de leitura mostra a mensagem. Tentar de novo sozinho não
  // conserta um arquivo de versão nova.
  retry: (_, _) => null,
);
