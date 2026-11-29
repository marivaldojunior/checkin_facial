import 'dart:math';

import 'package:checkin_facial_app/src/features/prova_de_vida/prova_de_vida_page.dart';
import 'package:checkin_facial_app/src/providers.dart';
import 'package:checkin_facial_core/checkin_facial_core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

Rosto rosto({
  double olhos = 0.95,
  double sorriso = 0.05,
  double anguloY = 0,
  int id = 1,
}) => Rosto(
  esquerda: 100,
  topo: 100,
  direita: 300,
  base: 300,
  anguloX: 0,
  anguloY: anguloY,
  anguloZ: 0,
  probabilidadeSorriso: sorriso,
  probabilidadeOlhoEsquerdoAberto: olhos,
  probabilidadeOlhoDireitoAberto: olhos,
  idDeRastreio: id,
);

FrameDeRostos frame(List<Rosto> rostos) =>
    FrameDeRostos(larguraImagem: 480, alturaImagem: 640, rostos: rostos);

/// Rostos que cumprem o desafio (a mesma ideia dos testes do `_core`).
List<Rosto> rostosQueCumprem(Desafio desafio) {
  final sinal = LimiaresProvaDeVida.sinalYParaEsquerda.toDouble();
  return switch (desafio) {
    Piscar() => [rosto(), rosto(olhos: 0.05), rosto()],
    Sorrir() => List.filled(
      LimiaresProvaDeVida.framesComSorriso,
      rosto(sorriso: 0.95),
    ),
    VirarCabeca(lado: LadoCabeca.esquerda) => [rosto(anguloY: 35 * sinal)],
    VirarCabeca(lado: LadoCabeca.direita) => [rosto(anguloY: -35 * sinal)],
  };
}

void main() {
  late FonteDeRostosFake fonte;
  late DateTime agora;
  late ProviderContainer container;

  Future<void> abrir(WidgetTester tester) async {
    fonte = FonteDeRostosFake();
    addTearDown(fonte.fechar);
    agora = DateTime(2026, 11, 29, 10);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          fonteDeRostosProvider.overrideWithValue(fonte),
          relogioProvider.overrideWithValue(() => agora),
          // Semente fixa: a ordem dos desafios é a mesma em toda execução.
          geradorAleatorioProvider.overrideWithValue(Random(3)),
        ],
        child: const MaterialApp(
          home: ProvaDeVidaPage(preview: ColoredBox(color: Colors.black)),
        ),
      ),
    );
    container = ProviderScope.containerOf(
      tester.element(find.byType(ProvaDeVidaPage)),
    );
  }

  Future<void> emitir(WidgetTester tester, List<Rosto> rostos) async {
    fonte.emitir(frame(rostos));
    // 2 pumps: o primeiro entrega o frame ao controller (o stream é
    // assíncrono) e muda o estado; o segundo redesenha a tela com o estado
    // novo. Com 1 pump só, a tela às vezes mostra o estado anterior.
    await tester.pump();
    await tester.pump();
  }

  /// Lê o desafio atual do estado, para o teste valer com qualquer sorteio.
  Desafio desafioAtual() =>
      (container.read(provaDeVidaProvider) as DesafioEmAndamento).desafio;

  Future<void> cumprirDesafioAtual(WidgetTester tester) async {
    for (final r in rostosQueCumprem(desafioAtual())) {
      await emitir(tester, [r]);
    }
  }

  testWidgets('mostra cada desafio, o progresso e a aprovação', (tester) async {
    await abrir(tester);
    expect(
      find.text('Posicione o rosto na frente da câmera para começar.'),
      findsOneWidget,
    );

    await emitir(tester, [rosto(), rosto(id: 2)]);
    expect(
      find.text('Deixe só uma pessoa na frente da câmera.'),
      findsOneWidget,
    );

    await emitir(tester, [rosto()]);
    for (var numero = 1; numero <= 3; numero++) {
      expect(find.text('Desafio $numero de 3'), findsOneWidget);
      expect(find.text(desafioAtual().instrucao), findsOneWidget);
      final barra = tester.widget<LinearProgressIndicator>(
        find.byType(LinearProgressIndicator),
      );
      expect(barra.value, (numero - 1) / 3);
      await cumprirDesafioAtual(tester);
    }

    expect(find.text('Prova de vida aprovada'), findsOneWidget);
    expect(find.text('Fazer de novo'), findsOneWidget);
  });

  testWidgets('conta o tempo e reprova no timeout; o botão reinicia', (
    tester,
  ) async {
    await abrir(tester);
    await emitir(tester, [rosto()]);
    expect(find.text('Tempo restante: 8 s'), findsOneWidget);

    // O timer do controller roda a cada 250 ms no relógio falso do teste.
    agora = agora.add(const Duration(milliseconds: 5500));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Tempo restante: 3 s'), findsOneWidget);

    agora = agora.add(const Duration(seconds: 3));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Prova de vida reprovada'), findsOneWidget);
    expect(find.text(MotivoReprovacao.tempoEsgotado.descricao), findsOneWidget);

    await tester.tap(find.text('Tentar de novo'));
    await tester.pump();
    expect(
      find.text('Posicione o rosto na frente da câmera para começar.'),
      findsOneWidget,
    );
  });

  testWidgets('reprova quando outro rosto aparece no meio', (tester) async {
    await abrir(tester);
    await emitir(tester, [rosto(id: 1)]);
    await emitir(tester, [rosto(id: 7)]);

    expect(find.text('Prova de vida reprovada'), findsOneWidget);
    expect(find.text(MotivoReprovacao.rostoTrocado.descricao), findsOneWidget);
  });
}
