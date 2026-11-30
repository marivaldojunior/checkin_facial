import 'package:checkin_facial_core/checkin_facial_core.dart';
import 'package:material_ui/material_ui.dart';

/// Painel único do modo de depuração (`Ambiente.mostrarDepuracao`).
///
/// Junta 2 painéis que antes eram separados:
///
/// - **Qualidade** (Fase 3 deste app): os números crus para calibrar os
///   limites no aparelho.
/// - **Câmera** (cópia da Fase 2 do App 2): a rotação, os tamanhos, a escala
///   e o deslocamento da conta das coordenadas.
///
/// Por que um painel só, com um flag só: as 2 partes respondem à mesma
/// pergunta ("o app vê o rosto como eu vejo?"). A fração do rosto da
/// qualidade depende do tamanho em pé, e o tamanho em pé depende da rotação
/// que a seção da câmera mostra. Com os 2 números lado a lado, um erro de
/// rotação aparece na hora como uma fração estranha.
///
/// Os motivos aparecem pelo nome do enum, e não pela mensagem: a pessoa que
/// calibra precisa saber qual critério falhou, e a mensagem de 2 critérios
/// pode ser parecida.
class PainelDeDepuracao extends StatelessWidget {
  const PainelDeDepuracao({
    super.key,
    required this.frame,
    required this.modo,
    required this.tamanhoDoPreview,
    this.limites,
    this.framesBonsSeguidos,
  });

  final FrameDeRostos? frame;

  /// O mesmo modo que o preview nativo e o pintor usam.
  final ModoDeEscala modo;

  /// O tamanho do preview na tela, do `LayoutBuilder` do visor. É o mesmo
  /// tamanho que os pintores recebem, porque todos estão no mesmo `Stack`.
  final Size tamanhoDoPreview;

  /// Sem limites, o painel não mostra a seção da qualidade. A tela de
  /// detecção usa isso: ela já mostra os motivos no rodapé.
  final LimitesDeQualidade? limites;

  /// Progresso da estabilidade, quando a qualidade ainda não foi aprovada.
  final int? framesBonsSeguidos;

  @override
  Widget build(BuildContext context) {
    final dpr = MediaQuery.devicePixelRatioOf(context);
    final limitesAtuais = limites;
    final qualidade = limitesAtuais == null
        ? const <String>[]
        : linhasDaQualidade(frame, limitesAtuais, framesBonsSeguidos);
    final camera = linhasDaCamera(frame, modo, tamanhoDoPreview, dpr);
    return DefaultTextStyle.merge(
      style: Theme.of(context).textTheme.bodySmall,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final linha in qualidade) Text(linha),
          if (qualidade.isNotEmpty) const Divider(height: 8),
          for (final linha in camera) Text(linha),
        ],
      ),
    );
  }

  static String _numero(double? v) => v == null ? '—' : '${v.round()}';

  /// Público para os testes: o texto da seção da qualidade.
  ///
  /// Sem frame, a seção fica vazia: a seção da câmera já diz que espera o
  /// primeiro frame.
  static List<String> linhasDaQualidade(
    FrameDeRostos? frame,
    LimitesDeQualidade limites,
    int? framesBonsSeguidos,
  ) {
    if (frame == null) return const [];
    final rosto = frame.principal;
    // Os motivos do frame isolado, sem a estabilidade: mostram o critério
    // que falha agora, mesmo enquanto a tela ainda mostra a mensagem
    // anterior.
    final motivos = AvaliadorDeQualidade.motivosDoFrame(frame, limites);
    // A fração usa a largura em pé, a mesma do `AvaliadorDeQualidade`.
    final fracao = rosto == null || frame.larguraEmPe <= 0
        ? null
        : rosto.largura / frame.larguraEmPe * 100;
    return [
      'Luz: ${_numero(frame.luminanciaMedia)} '
          '(mín. ${_numero(limites.luminanciaMinima)})',
      'Rosto: ${_numero(fracao)}% da largura '
          '(mín. ${(limites.fracaoMinimaDoRosto * 100).round()}%)',
      if (rosto != null)
        'Ângulos: X ${_numero(rosto.anguloX)}° · '
            'Y ${_numero(rosto.anguloY)}° · Z ${_numero(rosto.anguloZ)}°',
      motivos.isEmpty
          ? 'Frame: ok'
          : 'Frame: ${motivos.map((m) => m.name).join(', ')}',
      if (framesBonsSeguidos != null)
        'Estável: $framesBonsSeguidos/${limites.framesParaAprovar}',
    ];
  }

  /// Público para os testes: o texto da seção da câmera.
  static List<String> linhasDaCamera(
    FrameDeRostos? frame,
    ModoDeEscala modo,
    Size tamanho,
    double dpr,
  ) {
    final previewNaTela =
        'Preview na tela: ${_tamanho(tamanho.width, tamanho.height)} dp '
        '(${_tamanho(tamanho.width * dpr, tamanho.height * dpr)} px)';
    final nomeDoModo = switch (modo) {
      ModoDeEscala.preencherCentro => 'FILL_CENTER',
      ModoDeEscala.ajustarCentro => 'FIT_CENTER',
    };
    if (frame == null || frame.larguraBruta == 0) {
      return [
        previewNaTela,
        'Modo: $nomeDoModo',
        'Esperando o primeiro frame…',
      ];
    }

    final conversor = ConversorDeCoordenadas.paraFrame(
      frame,
      larguraTela: tamanho.width,
      alturaTela: tamanho.height,
      modo: modo,
    );
    // Em FILL_CENTER, um rosto na faixa cortada conta na análise, mas a
    // pessoa não o vê. Este número mostra esse caso.
    final foraDaTela = frame.rostos
        .where((r) => !conversor.visivel(conversor.paraTela(r.caixa)))
        .length;
    final larguraPreview = frame.larguraPreview;
    final alturaPreview = frame.alturaPreview;
    return [
      'Lente: ${frame.lente.name} · espelho: '
          '${conversor.espelhar ? 'sim' : 'não'}',
      'Rotação do frame: ${frame.rotacao.graus}°',
      'Imagem bruta: ${_tamanho(frame.larguraBruta, frame.alturaBruta)}'
          ' · em pé: ${_tamanho(frame.larguraEmPe, frame.alturaEmPe)}',
      larguraPreview == null || alturaPreview == null
          ? 'Preview (stream): desconhecido'
          : 'Preview (stream): ${_tamanho(larguraPreview, alturaPreview)}',
      previewNaTela,
      'Modo: $nomeDoModo · escala ${conversor.escala.toStringAsFixed(3)}',
      'Deslocamento: X ${conversor.deslocamentoX.toStringAsFixed(1)} · '
          'Y ${conversor.deslocamentoY.toStringAsFixed(1)} dp',
      'Rostos: ${frame.rostos.length} · fora da tela: $foraDaTela',
    ];
  }

  static String _tamanho(double largura, double altura) =>
      '${largura.round()} × ${altura.round()}';
}
