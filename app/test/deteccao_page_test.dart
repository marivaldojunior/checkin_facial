import 'package:checkin_facial_app/src/features/deteccao/deteccao_page.dart';
import 'package:checkin_facial_app/src/providers.dart';
import 'package:checkin_facial_core/checkin_facial_core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('mostra as medidas do maior rosto', (tester) async {
    final fonte = FonteDeRostosFake();
    addTearDown(fonte.fechar);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          fonteDeRostosProvider.overrideWithValue(fonte),
          // O controle nativo chama o Pigeon, que não existe nos testes.
          controleDaCameraProvider.overrideWithValue(ControleDaCameraFake()),
        ],
        child: const MaterialApp(
          home: DeteccaoPage(preview: ColoredBox(color: Colors.black)),
        ),
      ),
    );
    expect(find.text('Posicione o rosto na frente da câmera.'), findsOneWidget);

    fonte.emitir(
      const FrameDeRostos(
        larguraBruta: 480,
        alturaBruta: 640,
        luminanciaMedia: 87.4,
        rostos: [
          Rosto(
            esquerda: 0,
            topo: 0,
            direita: 40,
            base: 40,
            anguloX: 0,
            anguloY: 0,
            anguloZ: 0,
          ),
          Rosto(
            esquerda: 100,
            topo: 100,
            direita: 300,
            base: 300,
            anguloX: 4.6,
            anguloY: -12.2,
            anguloZ: 1,
            contorno: [Ponto(100, 100), Ponto(300, 100), Ponto(200, 300)],
            probabilidadeSorriso: 0.87,
            probabilidadeOlhoEsquerdoAberto: 0.9,
          ),
        ],
      ),
    );
    await tester.pump();

    expect(find.text('2 rostos (medidas do maior)'), findsOneWidget);
    expect(find.text('Sorriso: 87%'), findsOneWidget);
    expect(
      find.text('Olhos abertos: esquerdo 90% · direito —'),
      findsOneWidget,
    );
    expect(find.text('Ângulos: X 5° · Y -12° · Z 1°'), findsOneWidget);
    // Fase 3: a luz crua e os motivos de recusa do frame, pelo nome.
    expect(find.text('Luz: 87 de 255'), findsOneWidget);
    expect(find.text('Qualidade: maisDeUmRosto'), findsOneWidget);
  });
}
