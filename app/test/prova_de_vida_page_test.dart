import 'dart:math';

import 'package:checkin_facial_app/src/ambiente.dart';
import 'package:checkin_facial_app/src/features/prova_de_vida/prova_de_vida_page.dart';
import 'package:checkin_facial_app/src/providers.dart';
import 'package:checkin_facial_core/checkin_facial_core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// Rosto bom com os limites padrão da qualidade: 200 px numa imagem de
/// 480 px (0,42 da largura), longe das bordas e de frente.
Rosto rosto({
  double olhos = 0.95,
  double sorriso = 0.05,
  double anguloY = 0,
  double tamanho = 200,
  int id = 1,
}) => Rosto(
  esquerda: 100,
  topo: 100,
  direita: 100 + tamanho,
  base: 100 + tamanho,
  anguloX: 0,
  anguloY: anguloY,
  anguloZ: 0,
  probabilidadeSorriso: sorriso,
  probabilidadeOlhoEsquerdoAberto: olhos,
  probabilidadeOlhoDireitoAberto: olhos,
  idDeRastreio: id,
);

FrameDeRostos frame(List<Rosto> rostos, {double luz = 120}) => FrameDeRostos(
  larguraBruta: 480,
  alturaBruta: 640,
  rostos: rostos,
  luminanciaMedia: luz,
);

const limites = LimitesDeQualidade();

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

  Future<void> abrir(
    WidgetTester tester, {
    Ambiente ambiente = Ambiente.dev,
  }) async {
    fonte = FonteDeRostosFake();
    addTearDown(fonte.fechar);
    agora = DateTime(2026, 11, 29, 10);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          ambienteProvider.overrideWithValue(ambiente),
          fonteDeRostosProvider.overrideWithValue(fonte),
          // O controle nativo chama o Pigeon, que não existe nos testes.
          controleDaCameraProvider.overrideWithValue(ControleDaCameraFake()),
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

  Future<void> emitir(
    WidgetTester tester,
    List<Rosto> rostos, {
    double luz = 120,
  }) async {
    fonte.emitir(frame(rostos, luz: luz));
    // 2 pumps: o primeiro entrega o frame ao controller (o stream é
    // assíncrono) e muda o estado; o segundo redesenha a tela com o estado
    // novo. Com 1 pump só, a tela às vezes mostra o estado anterior.
    await tester.pump();
    await tester.pump();
  }

  /// A prova só começa (ou volta da pausa) depois de N frames bons seguidos.
  Future<void> posicionar(WidgetTester tester) async {
    for (var i = 0; i < limites.framesParaAprovar; i++) {
      await emitir(tester, [rosto()]);
    }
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
    expect(find.text(MotivoRecusa.semRosto.mensagem), findsOneWidget);

    await emitir(tester, [rosto(), rosto(tamanho: 80, id: 2)]);
    expect(find.text(MotivoRecusa.maisDeUmRosto.mensagem), findsOneWidget);

    await posicionar(tester);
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
    await posicionar(tester);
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
    expect(find.text(MotivoRecusa.semRosto.mensagem), findsOneWidget);
  });

  testWidgets('reprova quando outro rosto aparece no meio', (tester) async {
    await abrir(tester);
    await posicionar(tester);
    await emitir(tester, [rosto(id: 7)]);

    expect(find.text('Prova de vida reprovada'), findsOneWidget);
    expect(find.text(MotivoReprovacao.rostoTrocado.descricao), findsOneWidget);
  });

  group('qualidade (Fase 3)', () {
    testWidgets('pede para corrigir a captura antes de começar', (
      tester,
    ) async {
      await abrir(tester);

      await emitir(tester, [rosto()], luz: 20);
      expect(find.text('Procure um lugar com mais luz.'), findsOneWidget);

      await emitir(tester, [rosto(tamanho: 100)]);
      expect(find.text('Aproxime o rosto.'), findsOneWidget);

      await emitir(tester, [rosto(anguloY: 30)]);
      expect(find.text('Olhe para a frente.'), findsOneWidget);
      expect(find.textContaining('Desafio'), findsNothing);

      await posicionar(tester);
      expect(find.text('Desafio 1 de 3'), findsOneWidget);
    });

    testWidgets('a perda de qualidade pausa o desafio e congela o tempo', (
      tester,
    ) async {
      await abrir(tester);
      await posicionar(tester);
      agora = agora.add(const Duration(seconds: 3));
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('Tempo restante: 5 s'), findsOneWidget);

      await emitir(tester, [rosto()], luz: 20);
      expect(find.text('Desafio 1 de 3 · pausado'), findsOneWidget);
      expect(find.text('Procure um lugar com mais luz.'), findsOneWidget);
      expect(find.text('Tempo restante: 5 s (parado)'), findsOneWidget);

      // O timer continua, mas só o limite de pausa diminui.
      agora = agora.add(const Duration(seconds: 4));
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('Tempo restante: 5 s (parado)'), findsOneWidget);
      expect(find.text('Limite de pausa: 6 s'), findsOneWidget);

      await posicionar(tester);
      expect(find.text('Desafio 1 de 3'), findsOneWidget);
      expect(find.text('Tempo restante: 5 s'), findsOneWidget);
    });

    testWidgets('a pausa longa demais reprova', (tester) async {
      await abrir(tester);
      await posicionar(tester);
      await emitir(tester, []);

      agora = agora.add(const Duration(seconds: 10));
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('Prova de vida reprovada'), findsOneWidget);
      expect(
        find.text(MotivoReprovacao.qualidadeInsuficiente.descricao),
        findsOneWidget,
      );
    });

    testWidgets('o dev mostra a luz, os ângulos e a estabilidade', (
      tester,
    ) async {
      await abrir(tester);
      await emitir(tester, [rosto()], luz: 87.4);

      expect(find.text('Luz: 87 (mín. 60)'), findsOneWidget);
      expect(find.text('Rosto: 42% da largura (mín. 30%)'), findsOneWidget);
      expect(find.text('Ângulos: X 0° · Y 0° · Z 0°'), findsOneWidget);
      expect(find.text('Frame: ok'), findsOneWidget);
      expect(
        find.text('Estável: 1/${limites.framesParaAprovar}'),
        findsOneWidget,
      );

      await emitir(tester, [rosto()], luz: 20);
      expect(find.text('Frame: poucaLuz'), findsOneWidget);
    });

    testWidgets('o prod não mostra a depuração', (tester) async {
      await abrir(tester, ambiente: Ambiente.prod);
      await emitir(tester, [rosto()], luz: 87);

      expect(find.textContaining('Luz:'), findsNothing);
      expect(find.textContaining('Ângulos:'), findsNothing);
    });
  });
}
