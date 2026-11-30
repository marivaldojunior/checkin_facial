import 'package:checkin_facial_core/checkin_facial_core.dart';
import 'package:material_ui/material_ui.dart';

/// Desenha a caixa de cada rosto e o contorno do rosto principal sobre o
/// preview, na rotação e com o espelho do frame.
///
/// O pintor recebe o tamanho real do widget em [paint] (`size`). Por isso a
/// conversão acontece aqui, e não no provider: o tamanho da tela muda com a
/// rotação do aparelho e com a barra do sistema.
///
/// O espelho é só do desenho. Os ângulos e as probabilidades do [Rosto]
/// continuam como o ML Kit mediu.
class PintorDeRostos extends CustomPainter {
  PintorDeRostos({
    required this.frame,
    this.modo = ModoDeEscala.preencherCentro,
  });

  final FrameDeRostos? frame;

  /// Precisa ser o mesmo `scaleType` do `PreviewView` nativo.
  final ModoDeEscala modo;

  static final _caixa = Paint()
    ..style = PaintingStyle.stroke
    ..strokeWidth = 2
    ..color = Colors.cyanAccent;

  static final _contorno = Paint()
    ..style = PaintingStyle.stroke
    ..strokeWidth = 2
    ..color = Colors.pinkAccent;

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
    for (final rosto in atual.rostos) {
      final r = conversor.paraTela(rosto.caixa);
      canvas.drawRect(
        Rect.fromLTWH(r.esquerda, r.topo, r.largura, r.altura),
        _caixa,
      );
      // O contorno passa pela mesma conta da caixa, ponto a ponto. Com uma
      // conta só para a caixa, o contorno sairia do lugar em paisagem.
      if (rosto.contorno.length > 2) {
        final caminho = Path()
          ..addPolygon([
            for (final p in conversor.contornoParaTela(rosto.contorno))
              Offset(p.x, p.y),
          ], true);
        canvas.drawPath(caminho, _contorno);
      }
    }
  }

  /// Só redesenha com um frame novo ou com outro modo do preview.
  @override
  bool shouldRepaint(PintorDeRostos antigo) =>
      antigo.frame != frame || antigo.modo != modo;
}
