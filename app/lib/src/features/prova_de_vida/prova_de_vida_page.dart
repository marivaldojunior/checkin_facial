import 'package:checkin_facial_core/checkin_facial_core.dart';
import 'package:checkin_facial_native/checkin_facial_native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../providers.dart';
import '../deteccao/deteccao_page.dart';
import '../qualidade/painel_de_depuracao.dart';

/// Fase 2: prova de vida com 3 desafios aleatórios (piscar, sorrir e virar a
/// cabeça) e prazo para cada um.
///
/// Fase 3: a prova só anda com a qualidade aprovada. A tela mostra o que a
/// pessoa precisa corrigir e, no `dev`, os números crus da qualidade.
///
/// A tela só mostra o estado. Todas as regras ficam na `ProvaDeVida` do
/// `_core`, testada sem Flutter.
class ProvaDeVidaPage extends ConsumerWidget {
  /// [preview] existe para os testes: o `AndroidView` real não roda no
  /// ambiente de teste do Flutter.
  const ProvaDeVidaPage({
    super.key,
    this.preview = const CameraPreviewNativa(),
  });

  final Widget preview;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final estado = ref.watch(provaDeVidaProvider);
    final frame = ref.watch(frameDeRostosProvider).value;
    final depuracao = ref.watch(ambienteProvider).mostrarDepuracao;
    final tema = Theme.of(context);

    return Scaffold(
      appBar: AppBar(title: const Text('Prova de vida')),
      body: Stack(
        fit: StackFit.expand,
        children: [
          preview,
          // O contorno dá retorno visual: a pessoa vê que o app achou o
          // rosto dela.
          IgnorePointer(
            child: CustomPaint(painter: PintorDeRostos(frame: frame)),
          ),
          if (depuracao)
            Positioned(
              left: 8,
              top: 8,
              child: Card(
                color: tema.colorScheme.surface.withValues(alpha: 0.8),
                child: Padding(
                  padding: const EdgeInsets.all(8),
                  child: PainelDeDepuracao(
                    frame: frame,
                    limites: ref.watch(limitesDeQualidadeProvider),
                    framesBonsSeguidos: switch (estado) {
                      AguardandoRosto(:final qualidade) ||
                      DesafioPausado(
                        :final qualidade,
                      ) => qualidade.framesBonsSeguidos,
                      _ => null,
                    },
                  ),
                ),
              ),
            ),
          Positioned(
            left: 16,
            right: 16,
            bottom: 24,
            child: Card(
              color: tema.colorScheme.surface.withValues(alpha: 0.9),
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: _Painel(
                  estado: estado,
                  reiniciar: ref.read(provaDeVidaProvider.notifier).reiniciar,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _Painel extends StatelessWidget {
  const _Painel({required this.estado, required this.reiniciar});

  final EstadoProvaDeVida estado;
  final VoidCallback reiniciar;

  /// Arredonda para cima: com 0,4 s restante, a tela mostra "1 s" e não
  /// "0 s" antes da reprovação.
  static int _segundos(Duration d) => (d.inMilliseconds + 999) ~/ 1000;

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);

    // O `switch` sobre a `sealed class` é exaustivo: um estado novo no
    // `_core` quebra a compilação aqui até a tela tratar o caso.
    return switch (estado) {
      // A tela mostra só o motivo principal. Vários textos ao mesmo tempo
      // confundem, e corrigir o primeiro muitas vezes corrige os outros.
      AguardandoRosto(:final qualidade) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(qualidade.principal.mensagem, style: tema.textTheme.titleMedium),
          const SizedBox(height: 4),
          const Text('A prova começa quando a imagem estiver boa.'),
        ],
      ),
      DesafioEmAndamento(
        :final desafio,
        :final numero,
        :final total,
        :final concluidos,
        :final tempoRestante,
      ) =>
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('Desafio $numero de $total', style: tema.textTheme.labelLarge),
            const SizedBox(height: 4),
            Text(desafio.instrucao, style: tema.textTheme.headlineSmall),
            const SizedBox(height: 12),
            LinearProgressIndicator(value: concluidos / total),
            const SizedBox(height: 8),
            Text('Tempo restante: ${_segundos(tempoRestante)} s'),
          ],
        ),
      DesafioPausado(
        :final desafio,
        :final numero,
        :final total,
        :final concluidos,
        :final tempoRestante,
        :final pausaRestante,
        :final qualidade,
      ) =>
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              'Desafio $numero de $total · pausado',
              style: tema.textTheme.labelLarge,
            ),
            const SizedBox(height: 4),
            // A correção vem antes da instrução do desafio: sem ela, o
            // desafio não volta.
            Text(
              qualidade.principal.mensagem,
              style: tema.textTheme.headlineSmall?.copyWith(
                color: tema.colorScheme.error,
              ),
            ),
            Text('Depois: ${desafio.instrucao.toLowerCase()}'),
            const SizedBox(height: 12),
            LinearProgressIndicator(value: concluidos / total),
            const SizedBox(height: 8),
            Text('Tempo restante: ${_segundos(tempoRestante)} s (parado)'),
            Text('Limite de pausa: ${_segundos(pausaRestante)} s'),
          ],
        ),
      Aprovado() => _Resultado(
        icone: Icons.check_circle,
        cor: tema.colorScheme.primary,
        titulo: 'Prova de vida aprovada',
        detalhe: 'Os 3 desafios foram concluídos.',
        acao: 'Fazer de novo',
        reiniciar: reiniciar,
      ),
      Reprovado(:final motivo) => _Resultado(
        icone: Icons.cancel,
        cor: tema.colorScheme.error,
        titulo: 'Prova de vida reprovada',
        detalhe: motivo.descricao,
        acao: 'Tentar de novo',
        reiniciar: reiniciar,
      ),
    };
  }
}

class _Resultado extends StatelessWidget {
  const _Resultado({
    required this.icone,
    required this.cor,
    required this.titulo,
    required this.detalhe,
    required this.acao,
    required this.reiniciar,
  });

  final IconData icone;
  final Color cor;
  final String titulo;
  final String detalhe;
  final String acao;
  final VoidCallback reiniciar;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icone, color: cor, size: 48),
        const SizedBox(height: 8),
        Text(titulo, style: Theme.of(context).textTheme.titleLarge),
        const SizedBox(height: 4),
        Text(detalhe, textAlign: TextAlign.center),
        const SizedBox(height: 12),
        FilledButton(onPressed: reiniciar, child: Text(acao)),
      ],
    );
  }
}
