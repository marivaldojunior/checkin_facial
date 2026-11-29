import 'package:checkin_facial_core/checkin_facial_core.dart';
import 'package:material_ui/material_ui.dart';

/// Números crus da qualidade, para calibrar os limites no aparelho (Fase 3).
///
/// Só aparece no flavor `dev` (`Ambiente.mostrarDepuracao`). Os motivos
/// aparecem pelo nome do enum, e não pela mensagem: a pessoa que calibra
/// precisa saber qual critério falhou, e a mensagem de 2 critérios pode ser
/// parecida.
class PainelDeDepuracao extends StatelessWidget {
  const PainelDeDepuracao({
    super.key,
    required this.frame,
    required this.limites,
    this.framesBonsSeguidos,
  });

  final FrameDeRostos? frame;
  final LimitesDeQualidade limites;

  /// Progresso da estabilidade, quando a qualidade ainda não foi aprovada.
  final int? framesBonsSeguidos;

  static String _numero(double? v) => v == null ? '—' : '${v.round()}';

  @override
  Widget build(BuildContext context) {
    final atual = frame;
    final estilo = Theme.of(context).textTheme.bodySmall;
    if (atual == null) {
      return Text('Depuração: sem frame', style: estilo);
    }
    final rosto = atual.principal;
    // Os motivos do frame isolado, sem a estabilidade: mostram o critério
    // que falha agora, mesmo enquanto a tela ainda mostra a mensagem
    // anterior.
    final motivos = AvaliadorDeQualidade.motivosDoFrame(atual, limites);
    final fracao = rosto == null || atual.larguraImagem <= 0
        ? null
        : rosto.largura / atual.larguraImagem * 100;
    final estavel = framesBonsSeguidos;

    return DefaultTextStyle.merge(
      style: estilo,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            'Luz: ${_numero(atual.luminanciaMedia)} '
            '(mín. ${_numero(limites.luminanciaMinima)})',
          ),
          Text(
            'Rosto: ${_numero(fracao)}% da largura '
            '(mín. ${(limites.fracaoMinimaDoRosto * 100).round()}%)',
          ),
          if (rosto != null)
            Text(
              'Ângulos: X ${_numero(rosto.anguloX)}° · '
              'Y ${_numero(rosto.anguloY)}° · Z ${_numero(rosto.anguloZ)}°',
            ),
          Text(
            motivos.isEmpty
                ? 'Frame: ok'
                : 'Frame: ${motivos.map((m) => m.name).join(', ')}',
          ),
          if (estavel != null)
            Text('Estável: $estavel/${limites.framesParaAprovar}'),
        ],
      ),
    );
  }
}
