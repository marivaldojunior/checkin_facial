import 'package:checkin_facial_app/src/ambiente.dart';
import 'package:checkin_facial_app/src/features/camera/pintor_de_rostos.dart';
import 'package:checkin_facial_app/src/features/depuracao/painel_de_depuracao.dart';
import 'package:checkin_facial_app/src/features/depuracao/pintor_de_depuracao.dart';
import 'package:checkin_facial_app/src/features/deteccao/deteccao_page.dart';
import 'package:checkin_facial_app/src/features/prova_de_vida/prova_de_vida_page.dart';
import 'package:checkin_facial_app/src/providers.dart';
import 'package:checkin_facial_core/checkin_facial_core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// Frontal, aparelho em pé: o buffer chega deitado e gira 270°.
const _frameEmPe = FrameDeRostos(
  larguraBruta: 1280,
  alturaBruta: 960,
  rotacao: RotacaoDaImagem.graus270,
  larguraPreview: 1440,
  alturaPreview: 1080,
  luminanciaMedia: 120,
  rostos: [
    // 384 px numa imagem em pé de 960: 40% da largura.
    Rosto(
      esquerda: 288,
      topo: 400,
      direita: 672,
      base: 784,
      anguloX: 0,
      anguloY: 0,
      anguloZ: 0,
      contorno: [Ponto(300, 400), Ponto(660, 400), Ponto(480, 784)],
    ),
  ],
);

void main() {
  late FonteDeRostosFake fonte;
  late ControleDaCameraFake controle;

  setUp(() {
    fonte = FonteDeRostosFake();
    controle = ControleDaCameraFake();
  });

  tearDown(() => fonte.fechar());

  Future<void> abrir(
    WidgetTester tester,
    Widget pagina, {
    Ambiente ambiente = Ambiente.dev,
  }) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          fonteDeRostosProvider.overrideWithValue(fonte),
          controleDaCameraProvider.overrideWithValue(controle),
          ambienteProvider.overrideWithValue(ambiente),
        ],
        child: MaterialApp(home: pagina),
      ),
    );
  }

  const preview = ColoredBox(color: Colors.black);

  testWidgets('ao abrir, manda a lente frontal e o modo atual para o nativo', (
    tester,
  ) async {
    await abrir(tester, const DeteccaoPage(preview: preview));
    await tester.pump();

    expect(controle.lentes, [LenteDaCamera.frontal]);
    expect(controle.modos, [ModoDeEscala.preencherCentro]);
  });

  testWidgets('no dev, o botão alterna entre FILL_CENTER e FIT_CENTER', (
    tester,
  ) async {
    await abrir(tester, const DeteccaoPage(preview: preview));

    await tester.tap(find.byTooltip('Mostrar a imagem inteira (FIT_CENTER)'));
    await tester.pump();

    expect(controle.modos.last, ModoDeEscala.ajustarCentro);
    expect(find.byTooltip('Preencher a tela (FILL_CENTER)'), findsOneWidget);
  });

  testWidgets('o prod não mostra o botão do modo nem a depuração', (
    tester,
  ) async {
    await abrir(
      tester,
      const DeteccaoPage(preview: preview),
      ambiente: Ambiente.prod,
    );
    fonte.emitir(_frameEmPe);
    await tester.pump();

    expect(
      find.byTooltip('Mostrar a imagem inteira (FIT_CENTER)'),
      findsNothing,
    );
    expect(find.byType(PainelDeDepuracao), findsNothing);
    // O prod também sincroniza: a lente e o modo valem nos 2 flavors.
    expect(controle.lentes, [LenteDaCamera.frontal]);
  });

  testWidgets('a prova de vida mostra a qualidade e a câmera num painel só', (
    tester,
  ) async {
    await abrir(tester, const ProvaDeVidaPage(preview: preview));
    fonte.emitir(_frameEmPe);
    await tester.pump();
    await tester.pump();

    expect(find.byType(PainelDeDepuracao), findsOneWidget);
    // A fração usa a largura em pé (960), e não a bruta (1280).
    expect(find.text('Rosto: 40% da largura (mín. 30%)'), findsOneWidget);
    expect(find.text('Frame: ok'), findsOneWidget);
    expect(find.text('Rotação do frame: 270°'), findsOneWidget);
    expect(
      find.text('Imagem bruta: 1280 × 960 · em pé: 960 × 1280'),
      findsOneWidget,
    );
    expect(find.text('Lente: frontal · espelho: sim'), findsOneWidget);
    expect(find.text('Preview (stream): 1440 × 1080'), findsOneWidget);
  });

  testWidgets('a detecção mostra só a câmera no painel', (tester) async {
    await abrir(tester, const DeteccaoPage(preview: preview));
    fonte.emitir(_frameEmPe);
    await tester.pump();

    expect(find.text('Rotação do frame: 270°'), findsOneWidget);
    expect(find.textContaining('da largura'), findsNothing);
  });

  group('PainelDeDepuracao', () {
    test('sem frame, a câmera espera e a qualidade fica vazia', () {
      expect(
        PainelDeDepuracao.linhasDaCamera(
          null,
          ModoDeEscala.ajustarCentro,
          const Size(400, 800),
          2,
        ),
        [
          'Preview na tela: 400 × 800 dp (800 × 1600 px)',
          'Modo: FIT_CENTER',
          'Esperando o primeiro frame…',
        ],
      );
      expect(
        PainelDeDepuracao.linhasDaQualidade(
          null,
          const LimitesDeQualidade(),
          null,
        ),
        isEmpty,
      );
    });

    test('conta os rostos que o FILL_CENTER cortou', () {
      // Em pé: 300x400 numa tela 300x800. FILL corta 150 px de cada lado
      // (na escala 2), então a faixa x < 75 da imagem fica fora da tela.
      // Com o espelho, essa faixa é a da direita da imagem (x > 225).
      const frame = FrameDeRostos(
        larguraBruta: 400,
        alturaBruta: 300,
        rotacao: RotacaoDaImagem.graus270,
        rostos: [
          Rosto(
            esquerda: 240,
            topo: 100,
            direita: 290,
            base: 150,
            anguloX: 0,
            anguloY: 0,
            anguloZ: 0,
          ),
          Rosto(
            esquerda: 120,
            topo: 100,
            direita: 180,
            base: 160,
            anguloX: 0,
            anguloY: 0,
            anguloZ: 0,
          ),
        ],
      );

      final linhas = PainelDeDepuracao.linhasDaCamera(
        frame,
        ModoDeEscala.preencherCentro,
        const Size(300, 800),
        1,
      );

      expect(linhas, contains('Lente: frontal · espelho: sim'));
      expect(linhas, contains('Rotação do frame: 270°'));
      expect(linhas, contains('Modo: FILL_CENTER · escala 2.000'));
      expect(linhas, contains('Deslocamento: X -150.0 · Y 0.0 dp'));
      expect(linhas, contains('Rostos: 2 · fora da tela: 1'));
      expect(linhas, contains('Preview (stream): desconhecido'));
    });

    test('a qualidade usa a largura em pé em 90°', () {
      final linhas = PainelDeDepuracao.linhasDaQualidade(
        const FrameDeRostos(
          larguraBruta: 1280,
          alturaBruta: 960,
          rotacao: RotacaoDaImagem.graus90,
          rostos: [
            Rosto(
              esquerda: 288,
              topo: 400,
              direita: 672,
              base: 784,
              anguloX: 0,
              anguloY: 0,
              anguloZ: 0,
            ),
          ],
        ),
        const LimitesDeQualidade(),
        3,
      );

      expect(linhas, contains('Rosto: 40% da largura (mín. 30%)'));
      expect(linhas, contains('Estável: 3/5'));
    });
  });

  group('pintores', () {
    test('PintorDeRostos só redesenha com outro frame ou outro modo', () {
      final pintor = PintorDeRostos(frame: _frameEmPe);

      expect(pintor.shouldRepaint(PintorDeRostos(frame: _frameEmPe)), isFalse);
      expect(pintor.shouldRepaint(PintorDeRostos(frame: null)), isTrue);
      expect(
        pintor.shouldRepaint(
          PintorDeRostos(frame: _frameEmPe, modo: ModoDeEscala.ajustarCentro),
        ),
        isTrue,
      );
    });

    test('PintorDeDepuracao só redesenha com outro frame ou outro modo', () {
      final pintor = PintorDeDepuracao(
        frame: _frameEmPe,
        modo: ModoDeEscala.preencherCentro,
      );

      expect(
        pintor.shouldRepaint(
          PintorDeDepuracao(
            frame: _frameEmPe,
            modo: ModoDeEscala.preencherCentro,
          ),
        ),
        isFalse,
      );
      expect(
        pintor.shouldRepaint(
          PintorDeDepuracao(
            frame: _frameEmPe,
            modo: ModoDeEscala.ajustarCentro,
          ),
        ),
        isTrue,
      );
    });

    testWidgets('os pintores desenham nas 4 rotações e nos 2 modos sem erro', (
      tester,
    ) async {
      for (final rotacao in RotacaoDaImagem.values) {
        for (final modo in ModoDeEscala.values) {
          final frame = FrameDeRostos(
            larguraBruta: 1280,
            alturaBruta: 960,
            rotacao: rotacao,
            rostos: _frameEmPe.rostos,
          );
          await tester.pumpWidget(
            Directionality(
              textDirection: TextDirection.ltr,
              child: Stack(
                children: [
                  CustomPaint(
                    size: const Size(300, 600),
                    painter: PintorDeRostos(frame: frame, modo: modo),
                  ),
                  CustomPaint(
                    size: const Size(300, 600),
                    painter: PintorDeDepuracao(frame: frame, modo: modo),
                  ),
                ],
              ),
            ),
          );
          expect(tester.takeException(), isNull);
        }
      }
    });
  });
}
