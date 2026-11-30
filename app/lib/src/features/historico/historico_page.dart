import 'package:checkin_facial_core/checkin_facial_core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../providers.dart';

/// Os check-ins feitos neste aparelho: data, hora e resultado.
class HistoricoPage extends ConsumerWidget {
  const HistoricoPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final historico = ref.watch(historicoProvider);
    final temRegistros = historico.value?.isNotEmpty ?? false;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Histórico de check-ins'),
        actions: [
          IconButton(
            tooltip: 'Apagar o histórico',
            icon: const Icon(Icons.delete_sweep_outlined),
            onPressed: temRegistros ? () => _apagar(context, ref) : null,
          ),
        ],
      ),
      body: switch (historico) {
        AsyncData(value: final registros) when registros.isEmpty =>
          const Center(
            child: Padding(
              padding: EdgeInsets.all(24),
              child: Text(
                'Nenhum check-in ainda. Cada tentativa de check-in aparece '
                'aqui, com o resultado.',
                textAlign: TextAlign.center,
              ),
            ),
          ),
        AsyncData(value: final registros) => _Lista(registros),
        AsyncError(:final error) => Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Text(
              error is HistoricoDeVersaoNova
                  ? 'O histórico foi gravado por uma versão mais nova do app. '
                        'Atualize o app para ver os registros.'
                  : 'Não foi possível ler o histórico.',
              textAlign: TextAlign.center,
            ),
          ),
        ),
        _ => const Center(child: CircularProgressIndicator()),
      },
    );
  }

  Future<void> _apagar(BuildContext context, WidgetRef ref) async {
    final confirmou = await showDialog<bool>(
      context: context,
      builder: (contexto) => AlertDialog(
        title: const Text('Apagar o histórico?'),
        content: const Text(
          'Todos os registros de check-in deste aparelho serão apagados. O '
          'cadastro do rosto continua.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(contexto).pop(false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(contexto).pop(true),
            child: const Text('Apagar'),
          ),
        ],
      ),
    );
    if (confirmou != true) return;
    await ref.read(repositorioDeHistoricoProvider).apagarTudo();
    ref.invalidate(historicoProvider);
  }
}

class _Lista extends ConsumerWidget {
  const _Lista(this.registros);

  final List<RegistroDeCheckin> registros;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tema = Theme.of(context);
    final resumo = ResumoDoHistorico.de(registros);
    final depuracao = ref.watch(ambienteProvider).mostrarDepuracao;
    return ListView.builder(
      // +1: o resumo no topo.
      itemCount: registros.length + 1,
      itemBuilder: (context, i) {
        if (i == 0) {
          return Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
            child: Text(
              '${resumo.total} tentativas · ${resumo.aprovados} aprovadas · '
              '${resumo.naoAprovados} não aprovadas',
              style: tema.textTheme.titleSmall,
            ),
          );
        }
        final r = registros[i - 1];
        final linhas = [
          formatarDataHora(r.dataHora),
          ?r.descricao,
          // A similaridade só existe no flavor dev (veja `registroDoCheckin`).
          if (depuracao && r.similaridade != null)
            'Similaridade: ${r.similaridade!.toStringAsFixed(3)}',
        ];
        return ListTile(
          leading: _Icone(r.resultado),
          title: Text(r.resultado.titulo),
          subtitle: Text(linhas.join('\n')),
          isThreeLine: linhas.length > 1,
        );
      },
    );
  }
}

class _Icone extends StatelessWidget {
  const _Icone(this.resultado);

  final ResultadoDoCheckin resultado;

  @override
  Widget build(BuildContext context) {
    final cores = Theme.of(context).colorScheme;
    final (icone, cor) = switch (resultado) {
      ResultadoDoCheckin.aprovado => (Icons.check_circle, cores.primary),
      ResultadoDoCheckin.rostoDiferente => (Icons.person_off, cores.error),
      ResultadoDoCheckin.reprovado => (Icons.cancel, cores.error),
      ResultadoDoCheckin.indisponivel => (Icons.help_outline, cores.outline),
    };
    return Icon(icone, color: cor);
  }
}

/// `dd/mm/aaaa hh:mm:ss`, no fuso do aparelho. O registro fica em UTC.
String formatarDataHora(DateTime data) {
  final l = data.toLocal();
  String dois(int n) => n.toString().padLeft(2, '0');
  return '${dois(l.day)}/${dois(l.month)}/${l.year} '
      '${dois(l.hour)}:${dois(l.minute)}:${dois(l.second)}';
}
