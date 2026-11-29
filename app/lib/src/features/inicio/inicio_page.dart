import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:checkin_facial_core/checkin_facial_core.dart';

import '../../providers.dart';
import '../deteccao/deteccao_page.dart';
import '../prova_de_vida/prova_de_vida_page.dart';

/// Tela inicial: pede a permissão de câmera e abre a detecção de rosto ou a
/// prova de vida.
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
          Text('App 3 · Fase 3', style: tema.textTheme.titleMedium),
          const SizedBox(height: 8),
          const Text(
            'Prova de vida com filtro de qualidade: a prova só anda com o '
            'rosto perto, de frente e com luz suficiente. Próximo passo: '
            'Fase 4 (reconhecimento do rosto).',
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
