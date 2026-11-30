import 'package:checkin_facial_core/checkin_facial_core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../providers.dart';
import '../depuracao/painel_de_depuracao.dart';
import '../depuracao/pintor_de_depuracao.dart';
import 'configuracao_da_camera.dart';
import 'pintor_de_rostos.dart';

/// Preview da câmera frontal com os desenhos por cima: os rostos sempre, e a
/// depuração no flavor `dev`.
///
/// As telas de detecção e de prova de vida usam este widget. Assim as 2
/// telas desenham com a mesma conta, o mesmo modo do preview e o mesmo modo
/// de depuração.
class VisorDaCamera extends ConsumerStatefulWidget {
  const VisorDaCamera({
    super.key,
    required this.preview,
    required this.rodape,
    this.limitesNaDepuracao,
    this.framesBonsSeguidos,
  });

  /// O preview nativo. Os testes trocam por um widget simples: o
  /// `AndroidView` real não roda no ambiente de teste do Flutter.
  final Widget preview;

  /// O cartão da parte de baixo, com o conteúdo de cada tela.
  final Widget rodape;

  /// Liga a seção da qualidade no painel de depuração.
  final LimitesDeQualidade? limitesNaDepuracao;

  /// Progresso da estabilidade da qualidade, para o painel de depuração.
  final int? framesBonsSeguidos;

  @override
  ConsumerState<VisorDaCamera> createState() => _VisorDaCameraState();
}

class _VisorDaCameraState extends ConsumerState<VisorDaCamera> {
  @override
  void initState() {
    super.initState();
    ref.read(modoDeEscalaProvider.notifier).sincronizar();
  }

  @override
  Widget build(BuildContext context) {
    final frame = ref.watch(frameDeRostosProvider).value;
    final modo = ref.watch(modoDeEscalaProvider);
    final depuracao = ref.watch(ambienteProvider).mostrarDepuracao;
    final tema = Theme.of(context);

    // O LayoutBuilder dá o tamanho do preview para o painel. Os pintores
    // recebem o mesmo tamanho em `paint`.
    return LayoutBuilder(
      builder: (context, restricoes) => Stack(
        fit: StackFit.expand,
        children: [
          widget.preview,
          // O contorno dá retorno visual: a pessoa vê que o app achou o
          // rosto dela. IgnorePointer: o overlay não pode roubar os toques
          // do preview.
          IgnorePointer(
            child: CustomPaint(
              painter: PintorDeRostos(frame: frame, modo: modo),
            ),
          ),
          if (depuracao) ...[
            IgnorePointer(
              child: CustomPaint(
                painter: PintorDeDepuracao(frame: frame, modo: modo),
              ),
            ),
            Positioned(
              left: 8,
              top: 8,
              right: 8,
              child: Align(
                alignment: Alignment.topLeft,
                child: IgnorePointer(
                  child: Card(
                    color: tema.colorScheme.surface.withValues(alpha: 0.8),
                    child: Padding(
                      padding: const EdgeInsets.all(8),
                      child: PainelDeDepuracao(
                        frame: frame,
                        modo: modo,
                        tamanhoDoPreview: restricoes.biggest,
                        limites: widget.limitesNaDepuracao,
                        framesBonsSeguidos: widget.framesBonsSeguidos,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
          Positioned(left: 16, right: 16, bottom: 24, child: widget.rodape),
        ],
      ),
    );
  }
}
