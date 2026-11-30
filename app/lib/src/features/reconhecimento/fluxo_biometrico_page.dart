import 'package:checkin_facial_core/checkin_facial_core.dart';
import 'package:checkin_facial_native/checkin_facial_native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../providers.dart';
import '../camera/configuracao_da_camera.dart';
import '../camera/visor_da_camera.dart';
import '../prova_de_vida/prova_de_vida_page.dart';
import 'fluxo_biometrico_controller.dart';

/// Fase 4: cadastro do rosto e check-in (comparação 1:1).
///
/// As 2 telas são a mesma: qualidade → prova de vida → captura. O pedido
/// decide o fim (cadastrar 3 amostras ou comparar 1). Todas as regras ficam
/// no `FluxoBiometrico` do `_core`.
///
/// Antes da câmera, a tela abre o modelo. Sem o arquivo, ela mostra
/// "modelo ausente" e não liga a câmera.
class FluxoBiometricoPage extends ConsumerWidget {
  /// [preview] existe para os testes: o `AndroidView` real não roda no
  /// ambiente de teste do Flutter.
  const FluxoBiometricoPage({
    super.key,
    required this.pedido,
    this.preview = const CameraPreviewNativa(),
  });

  final PedidoDoFluxo pedido;
  final Widget preview;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final depuracao = ref.watch(ambienteProvider).mostrarDepuracao;
    return Scaffold(
      appBar: AppBar(
        title: Text(pedido.cadastro ? 'Cadastro do rosto' : 'Check-in'),
        actions: [if (depuracao) const BotaoDoModoDeEscala()],
      ),
      body: switch (ref.watch(modeloProvider)) {
        AsyncData(value: ModeloPronto()) => _ComCamera(
          pedido: pedido,
          preview: preview,
        ),
        AsyncData(value: ModeloAusente(:final caminho)) => _Aviso(
          titulo: 'Modelo ausente',
          texto:
              'O arquivo $caminho não está no app. Veja como obter o modelo '
              'em app/assets/modelos/README.md e gere o app de novo.',
        ),
        AsyncData(value: ModeloInvalido(:final detalhe)) => _Aviso(
          titulo: 'Modelo inválido',
          texto: 'O app não consegue usar este modelo: $detalhe',
        ),
        AsyncError(:final error) => _Aviso(
          titulo: 'Erro ao abrir o modelo',
          texto: '$error',
        ),
        AsyncLoading() => const Center(child: CircularProgressIndicator()),
      },
    );
  }
}

class _Aviso extends StatelessWidget {
  const _Aviso({required this.titulo, required this.texto});

  final String titulo;
  final String texto;

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.extension_off, size: 48, color: tema.colorScheme.error),
            const SizedBox(height: 8),
            Text(titulo, style: tema.textTheme.titleLarge),
            const SizedBox(height: 8),
            Text(texto, textAlign: TextAlign.center),
          ],
        ),
      ),
    );
  }
}

class _ComCamera extends ConsumerWidget {
  const _ComCamera({required this.pedido, required this.preview});

  final PedidoDoFluxo pedido;
  final Widget preview;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final provider = fluxoBiometricoProvider(pedido);
    final estado = ref.watch(provider);
    final tema = Theme.of(context);
    return VisorDaCamera(
      preview: preview,
      limitesNaDepuracao: ref.watch(limitesDeQualidadeProvider),
      framesBonsSeguidos: switch (estado) {
        FluxoNaProvaDeVida(
          prova: AguardandoRosto(:final qualidade) ||
              DesafioPausado(:final qualidade),
        ) ||
        FluxoPosicionando(:final qualidade) => qualidade.framesBonsSeguidos,
        _ => null,
      },
      rodape: Card(
        color: tema.colorScheme.surface.withValues(alpha: 0.9),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: _PainelDoFluxo(
            estado: estado,
            reiniciar: ref.read(provider.notifier).reiniciar,
            mostrarSimilaridade: ref.watch(ambienteProvider).mostrarDepuracao,
          ),
        ),
      ),
    );
  }
}

class _PainelDoFluxo extends StatelessWidget {
  const _PainelDoFluxo({
    required this.estado,
    required this.reiniciar,
    required this.mostrarSimilaridade,
  });

  final EstadoDoFluxo estado;
  final VoidCallback reiniciar;
  final bool mostrarSimilaridade;

  static String _numero(double valor) =>
      valor.toStringAsFixed(2).replaceAll('.', ',');

  static String _rotulo(int amostra, int total) =>
      total == 1 ? 'Captura do rosto' : 'Amostra $amostra de $total';

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    return switch (estado) {
      FluxoNaProvaDeVida(:final prova) => PainelDaProvaDeVida(
        estado: prova,
        reiniciar: reiniciar,
      ),
      FluxoPosicionando(:final qualidade, :final amostra, :final total) =>
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(_rotulo(amostra, total), style: tema.textTheme.labelLarge),
            const SizedBox(height: 4),
            Text(
              qualidade.principal.mensagem,
              style: tema.textTheme.headlineSmall,
            ),
            const Text('Fique parado, olhando para a câmera.'),
            const SizedBox(height: 12),
            LinearProgressIndicator(value: (amostra - 1) / total),
          ],
        ),
      FluxoCapturando(:final amostra, :final total) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(_rotulo(amostra, total), style: tema.textTheme.labelLarge),
          const SizedBox(height: 4),
          Text('Capturando…', style: tema.textTheme.headlineSmall),
          const SizedBox(height: 12),
          LinearProgressIndicator(value: (amostra - 0.5) / total),
        ],
      ),
      FluxoCadastrado() => CartaoDeResultado(
        icone: Icons.check_circle,
        cor: tema.colorScheme.primary,
        titulo: 'Rosto cadastrado',
        detalhe:
            'O app guardou só o vetor do rosto, cifrado neste aparelho. '
            'Nenhuma foto foi gravada.',
        acao: 'Concluir',
        reiniciar: () => Navigator.of(context).pop(),
      ),
      FluxoComparado(:final resultado) => _resultado(tema, resultado),
      FluxoFalhou(:final motivo, :final reprovacao) => CartaoDeResultado(
        icone: Icons.cancel,
        cor: tema.colorScheme.error,
        titulo: 'Não deu certo',
        detalhe: [motivo.mensagem, ?reprovacao?.descricao].join('\n'),
        acao: 'Tentar de novo',
        reiniciar: reiniciar,
      ),
    };
  }

  /// A similaridade aparece só no `dev`: no `prod`, o número ajudaria uma
  /// pessoa a ajustar um ataque (por exemplo, a luz de uma foto) até passar.
  Widget _resultado(ThemeData tema, ResultadoDaComparacao resultado) =>
      switch (resultado) {
        MesmaPessoa(:final similaridade, :final limiar) => CartaoDeResultado(
          icone: Icons.verified_user,
          cor: tema.colorScheme.primary,
          titulo: 'Check-in confirmado',
          detalhe: 'O rosto confere com o cadastro.',
          acao: 'Fazer de novo',
          reiniciar: reiniciar,
          depuracao: mostrarSimilaridade
              ? 'Similaridade: ${_numero(similaridade)} '
                    '(limiar ${_numero(limiar)})'
              : null,
        ),
        OutraPessoa(:final similaridade, :final limiar) => CartaoDeResultado(
          icone: Icons.person_off,
          cor: tema.colorScheme.error,
          titulo: 'Rosto não reconhecido',
          detalhe: 'O rosto não confere com o cadastro.',
          acao: 'Tentar de novo',
          reiniciar: reiniciar,
          depuracao: mostrarSimilaridade
              ? 'Similaridade: ${_numero(similaridade)} '
                    '(limiar ${_numero(limiar)})'
              : null,
        ),
        ComparacaoIndisponivel(:final motivo) => CartaoDeResultado(
          icone: Icons.help_outline,
          cor: tema.colorScheme.tertiary,
          titulo: 'Comparação indisponível',
          detalhe: motivo.mensagem,
          acao: 'Tentar de novo',
          reiniciar: reiniciar,
        ),
      };
}
