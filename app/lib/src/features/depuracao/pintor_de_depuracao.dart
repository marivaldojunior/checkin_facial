import 'package:checkin_facial_core/checkin_facial_core.dart';
import 'package:material_ui/material_ui.dart';

/// Desenha a grade da imagem analisada e marca os 4 cantos do buffer bruto.
///
/// Cópia do pintor da Fase 2 do App 2 (tradutor_visual), com o frame de
/// rostos. Ele fica por cima do `PintorDeRostos`.
///
/// Serve para conferir o alinhamento no aparelho, sem imprimir números:
/// - Em `FIT_CENTER`, o contorno da grade precisa coincidir com a borda da
///   imagem do preview (onde começam as faixas pretas). Se não coincidir, o
///   preview e a análise não têm o mesmo campo de visão.
/// - Em `FILL_CENTER`, os cantos ficam fora da tela. O marcador vazio na
///   borda mostra para que lado o canto saiu.
/// - Os rótulos usam as coordenadas do **buffer bruto**. Assim você vê onde
///   o (0,0) do sensor cai em cada rotação e com o espelho da frontal.
/// - Para conferir o espelho com o rosto: mova o rosto para a direita da
///   tela. O contorno precisa ir junto, no mesmo lado, em retrato e nas 2
///   paisagens. Se ele for para o lado oposto, o espelho está errado.
class PintorDeDepuracao extends CustomPainter {
  PintorDeDepuracao({required this.frame, required this.modo});

  final FrameDeRostos? frame;
  final ModoDeEscala modo;

  /// 4 divisões dão quadrados grandes o bastante para comparar com o preview.
  static const divisoes = 4;

  static const _coresDosCantos = [
    Colors.redAccent,
    Colors.yellowAccent,
    Colors.cyanAccent,
    Colors.pinkAccent,
  ];

  static final _grade = Paint()
    ..style = PaintingStyle.stroke
    ..strokeWidth = 1
    ..color = const Color(0x99FFFFFF);

  static final _borda = Paint()
    ..style = PaintingStyle.stroke
    ..strokeWidth = 3
    ..color = Colors.orangeAccent;

  @override
  void paint(Canvas canvas, Size size) {
    final atual = frame;
    if (atual == null || atual.larguraBruta == 0) return;

    final conversor = ConversorDeCoordenadas.paraFrame(
      atual,
      larguraTela: size.width,
      alturaTela: size.height,
      modo: modo,
    );
    _desenharGrade(canvas, conversor);
    _desenharCantos(canvas, size, conversor, atual);
  }

  /// A grade é desenhada no referencial em pé: as linhas ficam retas na tela
  /// em qualquer rotação.
  void _desenharGrade(Canvas canvas, ConversorDeCoordenadas conversor) {
    final largura = conversor.larguraEmPe;
    final altura = conversor.alturaEmPe;
    for (var i = 0; i <= divisoes; i++) {
      final pincel = i == 0 || i == divisoes ? _borda : _grade;
      final x = largura * i / divisoes;
      final y = altura * i / divisoes;
      canvas
        ..drawLine(
          _offset(conversor.pontoEmPeParaTela(Ponto(x, 0))),
          _offset(conversor.pontoEmPeParaTela(Ponto(x, altura))),
          pincel,
        )
        ..drawLine(
          _offset(conversor.pontoEmPeParaTela(Ponto(0, y))),
          _offset(conversor.pontoEmPeParaTela(Ponto(largura, y))),
          pincel,
        );
    }
  }

  void _desenharCantos(
    Canvas canvas,
    Size size,
    ConversorDeCoordenadas conversor,
    FrameDeRostos frame,
  ) {
    final l = frame.larguraBruta;
    final a = frame.alturaBruta;
    final cantos = [Ponto(0, 0), Ponto(l, 0), Ponto(l, a), Ponto(0, a)];
    for (var i = 0; i < cantos.length; i++) {
      final naTela = _offset(conversor.pontoBrutoParaTela(cantos[i]));
      // Meio pixel de folga: em FIT o canto cai exatamente na borda.
      final visivel = (Offset.zero & size).inflate(0.5).contains(naTela);
      final marcador = Offset(
        naTela.dx.clamp(0, size.width),
        naTela.dy.clamp(0, size.height),
      );
      final cor = _coresDosCantos[i];
      canvas.drawCircle(
        marcador,
        10,
        Paint()
          ..color = cor
          ..style = visivel ? PaintingStyle.fill : PaintingStyle.stroke
          ..strokeWidth = 3,
      );
      final rotulo =
          '(${cantos[i].x.toInt()},${cantos[i].y.toInt()})'
          '${visivel ? '' : ' fora'}';
      _escrever(canvas, size, rotulo, marcador, cor);
    }
  }

  /// O rótulo fica do lado de dentro da tela, perto do marcador.
  void _escrever(
    Canvas canvas,
    Size size,
    String texto,
    Offset marcador,
    Color cor,
  ) {
    final pintor = TextPainter(
      text: TextSpan(
        text: texto,
        style: TextStyle(
          color: cor,
          fontSize: 12,
          fontWeight: FontWeight.bold,
          backgroundColor: const Color(0xAA000000),
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    final x = marcador.dx < size.width / 2
        ? marcador.dx + 14
        : marcador.dx - 14 - pintor.width;
    final y = marcador.dy < size.height / 2
        ? marcador.dy + 14
        : marcador.dy - 14 - pintor.height;
    pintor
      ..paint(canvas, Offset(x, y))
      ..dispose();
  }

  static Offset _offset(Ponto p) => Offset(p.x, p.y);

  @override
  bool shouldRepaint(PintorDeDepuracao antigo) =>
      antigo.frame != frame || antigo.modo != modo;
}
