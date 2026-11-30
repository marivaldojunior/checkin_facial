import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:checkin_facial_core/checkin_facial_core.dart';

import '../../providers.dart';
import '../deteccao/deteccao_page.dart';
import '../historico/historico_page.dart';
import '../prova_de_vida/prova_de_vida_page.dart';
import '../reconhecimento/consentimento_page.dart';
import '../reconhecimento/fluxo_biometrico_controller.dart';
import '../reconhecimento/fluxo_biometrico_page.dart';

/// Tela inicial: pede a permissão de câmera e abre a detecção de rosto, a
/// prova de vida, o cadastro e o check-in.
class InicioPage extends ConsumerWidget {
  const InicioPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tema = Theme.of(context);
    final permissao = ref.watch(permissaoCameraProvider);
    // A câmera só abre com a permissão concedida: sem permissão, o CameraX
    // falha ao vincular e o preview fica preto.
    final cameraLiberada = permissao.value == PermissaoCamera.concedida;
    void abrir(Widget pagina) =>
        Navigator.of(context)
            .push(MaterialPageRoute<void>(builder: (_) => pagina));

    return Scaffold(
      appBar: AppBar(title: Text(ref.watch(ambienteProvider).nomeDoApp)),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text('App 3 · Fase 5', style: tema.textTheme.titleMedium),
          const SizedBox(height: 8),
          const Text(
            'Reconhecimento: cadastre o rosto (3 amostras, depois da prova de '
            'vida) e faça o check-in, que compara o rosto com o cadastro.',
          ),
          const SizedBox(height: 16),
          Card(
            child: ListTile(
              leading: const Icon(Icons.photo_camera_outlined),
              title: const Text('Permissão de câmera'),
              subtitle: Text(switch (permissao) {
                AsyncData(:final value) => _descricao(value),
                AsyncError() => 'Erro ao consultar a permissão',
                _ => 'Consultando…',
              }),
              trailing: permissao.value == PermissaoCamera.negada
                  ? FilledButton(
                      onPressed: () async {
                        await ref
                            .read(fontePermissaoCameraProvider)
                            .solicitar();
                        ref.invalidate(permissaoCameraProvider);
                      },
                      child: const Text('Permitir'),
                    )
                  : null,
            ),
          ),
          const SizedBox(height: 16),
          FilledButton.icon(
            onPressed: cameraLiberada
                ? () => abrir(const ProvaDeVidaPage())
                : null,
            icon: const Icon(Icons.verified_user_outlined),
            label: const Text('Fazer a prova de vida'),
          ),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            onPressed: cameraLiberada
                ? () => abrir(const DeteccaoPage())
                : null,
            icon: const Icon(Icons.face_retouching_natural),
            label: const Text('Abrir detecção de rosto'),
          ),
          const SizedBox(height: 24),
          _Reconhecimento(cameraLiberada: cameraLiberada, abrir: abrir),
        ],
      ),
    );
  }

  static String _descricao(PermissaoCamera permissao) => switch (permissao) {
    PermissaoCamera.concedida => 'Concedida',
    PermissaoCamera.negada => 'Negada',
    PermissaoCamera.negadaPermanentemente =>
      'Bloqueada: libere nas configurações do Android',
  };
}

/// Seção da Fase 4: a situação do modelo e do cadastro, e os botões.
class _Reconhecimento extends ConsumerWidget {
  const _Reconhecimento({required this.cameraLiberada, required this.abrir});

  final bool cameraLiberada;
  final void Function(Widget pagina) abrir;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tema = Theme.of(context);
    final modeloPresente = ref.watch(modeloPresenteProvider).value ?? false;
    final cadastro = ref.watch(cadastroProvider);
    final cadastrado = cadastro.value != null;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('Reconhecimento', style: tema.textTheme.titleMedium),
        Card(
          child: Column(
            children: [
              ListTile(
                leading: const Icon(Icons.memory),
                title: const Text('Modelo de reconhecimento'),
                subtitle: Text(switch (ref.watch(modeloPresenteProvider)) {
                  AsyncData(value: true) => 'Pronto',
                  AsyncData(value: false) =>
                    'Modelo ausente: veja assets/modelos/README.md',
                  AsyncError() => 'Erro ao consultar o modelo',
                  AsyncLoading() => 'Consultando…',
                }),
              ),
              ListTile(
                leading: const Icon(Icons.face),
                title: const Text('Cadastro do rosto'),
                subtitle: Text(switch (cadastro) {
                  AsyncData(value: final Cadastro c) =>
                    'Cadastrado em ${_data(c.criadoEm)} '
                        '(${c.amostras} amostras)',
                  AsyncData() => 'Sem cadastro',
                  // Um cadastro que não abre (formato antigo ou chave
                  // perdida) pode ser excluído e feito de novo.
                  AsyncError() =>
                    'Cadastro ilegível: exclua e cadastre de novo',
                  AsyncLoading() => 'Consultando…',
                }),
              ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        FilledButton.icon(
          onPressed: cameraLiberada && modeloPresente
              ? () => abrir(const ConsentimentoPage())
              : null,
          icon: const Icon(Icons.how_to_reg),
          label: Text(cadastrado ? 'Cadastrar de novo' : 'Cadastrar rosto'),
        ),
        const SizedBox(height: 8),
        FilledButton.icon(
          onPressed: cameraLiberada && modeloPresente && cadastrado
              ? () => abrir(
                  const FluxoBiometricoPage(pedido: PedidoDoFluxo.checkin()),
                )
              : null,
          icon: const Icon(Icons.login),
          label: const Text('Fazer check-in'),
        ),
        const SizedBox(height: 8),
        // O histórico abre sem câmera e sem modelo: ele só lê o arquivo.
        OutlinedButton.icon(
          onPressed: () => abrir(const HistoricoPage()),
          icon: const Icon(Icons.history),
          label: const Text('Histórico de check-ins'),
        ),
        const SizedBox(height: 8),
        TextButton.icon(
          onPressed: cadastrado || cadastro.hasError
              ? () => _excluir(context, ref)
              : null,
          icon: const Icon(Icons.delete_outline),
          label: const Text('Excluir cadastro'),
        ),
      ],
    );
  }

  static String _data(DateTime data) {
    final local = data.toLocal();
    String dois(int n) => n.toString().padLeft(2, '0');
    return '${dois(local.day)}/${dois(local.month)}/${local.year}';
  }

  /// A exclusão é o direito de eliminação da LGPD (art. 18, VI). Ela apaga o
  /// vetor e a data do consentimento, e não tem como desfazer.
  Future<void> _excluir(BuildContext context, WidgetRef ref) async {
    final confirmou = await showDialog<bool>(
      context: context,
      builder: (contexto) => AlertDialog(
        title: const Text('Excluir o cadastro?'),
        content: const Text(
          'O vetor do rosto e a data do consentimento serão apagados deste '
          'aparelho. Não dá para desfazer.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(contexto).pop(false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(contexto).pop(true),
            child: const Text('Excluir'),
          ),
        ],
      ),
    );
    if (confirmou != true) return;
    await ref.read(repositorioDeCadastroProvider).excluir();
    ref.invalidate(cadastroProvider);
    if (context.mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('Cadastro excluído.')));
    }
  }
}
