import 'package:checkin_facial_core/checkin_facial_core.dart';
import 'package:checkin_facial_native/checkin_facial_native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../providers.dart';
import '../camera/configuracao_da_camera.dart';
import '../camera/visor_da_camera.dart';

/// Fase 1: detecção de rosto na câmera frontal, com o contorno desenhado
/// sobre o preview e os números que a prova de vida (Fase 2) vai usar.
///
/// Fase 3: mostra também a luminância e os motivos de recusa da qualidade do
/// frame atual. É a tela para calibrar os limites no aparelho.
///
/// Base de câmera nova (ADR 0004): o contorno fica certo em retrato e nas 2
/// paisagens. No `dev`, a tela mostra também a grade e os números da câmera.
class DeteccaoPage extends ConsumerWidget {
  /// [preview] existe para os testes: o `AndroidView` real não roda no
  /// ambiente de teste do Flutter.
  const DeteccaoPage({super.key, this.preview = const CameraPreviewNativa()});

  final Widget preview;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final frame = ref.watch(frameDeRostosProvider).value;
    final principal = frame?.principal;
    final limites = ref.watch(limitesDeQualidadeProvider);
    final tema = Theme.of(context);
    final depuracao = ref.watch(ambienteProvider).mostrarDepuracao;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Detecção de rosto'),
        actions: [if (depuracao) const BotaoDoModoDeEscala()],
      ),
      // Sem `limitesNaDepuracao`: o rodapé desta tela já mostra a luz e os
      // motivos da qualidade. O painel mostra só os números da câmera.
      body: VisorDaCamera(
        preview: preview,
        rodape: Card(
          color: tema.colorScheme.surface.withValues(alpha: 0.9),
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: principal == null
                ? const Text('Posicione o rosto na frente da câmera.')
                : _Medidas(rosto: principal, frame: frame!, limites: limites),
          ),
        ),
      ),
    );
  }
}

class _Medidas extends StatelessWidget {
  const _Medidas({
    required this.rosto,
    required this.frame,
    required this.limites,
  });

  final Rosto rosto;
  final FrameDeRostos frame;
  final LimitesDeQualidade limites;

  /// `null` vira "—": o ML Kit não calcula a probabilidade com o rosto muito
  /// de lado.
  static String _porcento(double? p) =>
      p == null ? '—' : '${(p * 100).round()}%';

  static String _graus(double g) => '${g.round()}°';

  @override
  Widget build(BuildContext context) {
    final total = frame.rostos.length;
    final luz = frame.luminanciaMedia;
    final motivos = AvaliadorDeQualidade.motivosDoFrame(frame, limites);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          total == 1 ? '1 rosto' : '$total rostos (medidas do maior)',
          style: Theme.of(context).textTheme.titleSmall,
        ),
        Text('Sorriso: ${_porcento(rosto.probabilidadeSorriso)}'),
        Text(
          'Olhos abertos: esquerdo ${_porcento(rosto.probabilidadeOlhoEsquerdoAberto)}'
          ' · direito ${_porcento(rosto.probabilidadeOlhoDireitoAberto)}',
        ),
        Text(
          'Ângulos: X ${_graus(rosto.anguloX)} · Y ${_graus(rosto.anguloY)}'
          ' · Z ${_graus(rosto.anguloZ)}',
        ),
        Text('Luz: ${luz == null ? '—' : luz.round()} de 255'),
        Text(
          motivos.isEmpty
              ? 'Qualidade: boa'
              : 'Qualidade: ${motivos.map((m) => m.name).join(', ')}',
        ),
      ],
    );
  }
}
