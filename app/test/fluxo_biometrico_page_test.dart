import 'dart:math';
import 'dart:typed_data';

import 'package:checkin_facial_app/src/ambiente.dart';
import 'package:checkin_facial_app/src/features/camera/visor_da_camera.dart';
import 'package:checkin_facial_app/src/features/reconhecimento/consentimento_page.dart';
import 'package:checkin_facial_app/src/features/reconhecimento/fluxo_biometrico_controller.dart';
import 'package:checkin_facial_app/src/features/reconhecimento/fluxo_biometrico_page.dart';
import 'package:checkin_facial_app/src/providers.dart';
import 'package:checkin_facial_core/checkin_facial_core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// Rosto bom com os limites padrão da qualidade (o mesmo do teste da prova).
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

FrameDeRostos frame(List<Rosto> rostos) => FrameDeRostos(
  larguraBruta: 480,
  alturaBruta: 640,
  rostos: rostos,
  luminanciaMedia: 120,
);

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

/// Recorte em que cada bloco de bytes tem um nível: com o gerador fake de 8
/// dimensões, cada nível vira 1 valor do embedding.
RostoRecortado recorteDe(List<int> niveis) {
  const total = 112 * 112 * 3;
  const porBloco = total ~/ 8;
  return RostoRecortado(
    rgb: Uint8List.fromList([
      for (var i = 0; i < total; i++) niveis[(i ~/ porBloco).clamp(0, 7)],
    ]),
    tamanho: 112,
  );
}

const pessoaA = [200, 50, 180, 60, 220, 40, 170, 90];
const pessoaB = [50, 200, 60, 180, 40, 220, 90, 170];

CapturaDoRosto capturaDe(List<int> pessoa) =>
    CapturaDoRosto(frame: frame([rosto()]), recorte: recorteDe(pessoa));

/// 1 frame bom basta para aprovar a qualidade: o teste trata das telas.
const limites1 = LimitesDeQualidade(framesParaAprovar: 1);

void main() {
  late FonteDeRostosFake fonte;
  late CapturadorDeRostoFake capturador;
  late RepositorioDeCadastroFake repositorio;
  late RepositorioDeHistoricoFake historico;
  late GeradorDeEmbeddingFake gerador;
  late ProviderContainer container;
  final agora = DateTime(2026, 11, 30, 10);

  setUp(() {
    capturador = CapturadorDeRostoFake();
    repositorio = RepositorioDeCadastroFake();
    historico = RepositorioDeHistoricoFake(relogio: () => agora);
    gerador = GeradorDeEmbeddingFake();
  });

  Future<void> cadastrarPessoaA() async => repositorio.salvar(
    Cadastro.dasAmostras(
      [await GeradorDeEmbeddingFake().gerar(recorteDe(pessoaA))],
      idDoModelo: gerador.idDoModelo,
      criadoEm: agora,
      consentimentoEm: agora,
    ),
  );

  Future<void> abrir(
    WidgetTester tester,
    Widget tela, {
    Ambiente ambiente = Ambiente.dev,
    DisponibilidadeDoModelo? modelo,
  }) async {
    fonte = FonteDeRostosFake();
    addTearDown(fonte.fechar);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          ambienteProvider.overrideWithValue(ambiente),
          fonteDeRostosProvider.overrideWithValue(fonte),
          controleDaCameraProvider.overrideWithValue(ControleDaCameraFake()),
          relogioProvider.overrideWithValue(() => agora),
          geradorAleatorioProvider.overrideWithValue(Random(3)),
          limitesDeQualidadeProvider.overrideWithValue(limites1),
          capturadorDeRostoProvider.overrideWithValue(capturador),
          repositorioDeCadastroProvider.overrideWithValue(repositorio),
          repositorioDeHistoricoProvider.overrideWithValue(historico),
          modeloProvider.overrideWith(
            (ref) async => modelo ?? ModeloPronto(gerador),
          ),
        ],
        child: MaterialApp(home: tela),
      ),
    );
    container = ProviderScope.containerOf(tester.element(find.byWidget(tela)));
    // O modelo abre de forma assíncrona: o 1º pump mostra o "carregando".
    await tester.pump();
    await tester.pump();
  }

  Future<void> emitir(WidgetTester tester, List<Rosto> rostos) async {
    fonte.emitir(frame(rostos));
    // A captura e o modelo são assíncronos: 3 pumps entregam o frame, a
    // resposta do capturador e o embedding.
    await tester.pump();
    await tester.pump();
    await tester.pump();
  }

  /// O desafio em andamento, ou `null` fora da prova. Lê o estado, para o
  /// teste valer com qualquer sorteio.
  Desafio? desafioAtual(PedidoDoFluxo pedido) => switch (container.read(
    fluxoBiometricoProvider(pedido),
  )) {
    FluxoNaProvaDeVida(prova: DesafioEmAndamento(:final desafio)) => desafio,
    _ => null,
  };

  Future<void> passarNaProva(WidgetTester tester, PedidoDoFluxo pedido) async {
    await emitir(tester, [rosto()]);
    for (
      var desafio = desafioAtual(pedido);
      desafio != null;
      desafio = desafioAtual(pedido)
    ) {
      for (final r in rostosQueCumprem(desafio)) {
        await emitir(tester, [r]);
      }
    }
  }

  Widget tela(PedidoDoFluxo pedido) => FluxoBiometricoPage(
    pedido: pedido,
    preview: const ColoredBox(color: Colors.black),
  );

  group('check-in', () {
    const pedido = PedidoDoFluxo.checkin();

    testWidgets('mesma pessoa: confirma e mostra a similaridade no dev', (
      tester,
    ) async {
      await cadastrarPessoaA();
      capturador.responder(capturaDe(pessoaA));
      await abrir(tester, tela(pedido));
      expect(find.text('Check-in'), findsOneWidget);
      expect(find.text(MotivoRecusa.semRosto.mensagem), findsOneWidget);

      await passarNaProva(tester, pedido);
      expect(find.text('Captura do rosto'), findsOneWidget);
      expect(find.text(MotivoRecusa.rostoVirado.mensagem), findsOneWidget);

      await emitir(tester, [rosto()]);

      expect(find.text('Check-in confirmado'), findsOneWidget);
      expect(find.text('Similaridade: 1,00 (limiar 0,50)'), findsOneWidget);
      expect(capturador.pedidos.single.tamanho, 112);

      // Fase 5: o check-in vai para o histórico, com a similaridade no dev.
      final registro = (await historico.listar()).single;
      expect(registro.resultado, ResultadoDoCheckin.aprovado);
      expect(registro.similaridade, closeTo(1, 1e-9));
    });

    testWidgets('outra pessoa: recusa, e o prod esconde a similaridade', (
      tester,
    ) async {
      await cadastrarPessoaA();
      capturador.responder(capturaDe(pessoaB));
      await abrir(tester, tela(pedido), ambiente: Ambiente.prod);

      await passarNaProva(tester, pedido);
      await emitir(tester, [rosto()]);

      expect(find.text('Rosto não reconhecido'), findsOneWidget);
      expect(find.textContaining('Similaridade'), findsNothing);
      // No prod, o histórico não guarda a similaridade (minimização).
      final registro = (await historico.listar()).single;
      expect(registro.resultado, ResultadoDoCheckin.rostoDiferente);
      expect(registro.similaridade, isNull);

      // "Tentar de novo" começa outra prova.
      await tester.tap(find.text('Tentar de novo'));
      await tester.pump();
      expect(find.text(MotivoRecusa.semRosto.mensagem), findsOneWidget);
    });

    testWidgets('a prova reprovada mostra o motivo', (tester) async {
      await abrir(tester, tela(pedido));
      await emitir(tester, [rosto()]);
      await emitir(tester, [rosto(id: 9)]);

      expect(find.text('Não deu certo'), findsOneWidget);
      expect(
        find.text(
          '${MotivoDaFalha.provaDeVidaReprovada.mensagem}\n'
          '${MotivoReprovacao.rostoTrocado.descricao}',
        ),
        findsOneWidget,
      );
      final registro = (await historico.listar()).single;
      expect(registro.resultado, ResultadoDoCheckin.reprovado);
      expect(registro.detalhe, MotivoReprovacao.rostoTrocado.name);
    });

    testWidgets('sem o modelo, avisa e não abre a câmera', (tester) async {
      await abrir(
        tester,
        tela(pedido),
        modelo: const ModeloAusente('assets/modelos/mobilefacenet.tflite'),
      );

      expect(find.text('Modelo ausente'), findsOneWidget);
      expect(find.byType(VisorDaCamera), findsNothing);
    });

    testWidgets('modelo inválido mostra o detalhe', (tester) async {
      await abrir(
        tester,
        tela(pedido),
        modelo: const ModeloInvalido('entrada [1, 3, 112, 112]'),
      );

      expect(find.text('Modelo inválido'), findsOneWidget);
      expect(find.textContaining('[1, 3, 112, 112]'), findsOneWidget);
    });
  });

  group('cadastro', () {
    final pedido = PedidoDoFluxo.cadastro(agora);

    testWidgets('3 amostras viram o cadastro, sem imagem', (tester) async {
      for (var i = 0; i < 3; i++) {
        capturador.responder(capturaDe(pessoaA));
      }
      await abrir(tester, tela(pedido));
      expect(find.text('Cadastro do rosto'), findsOneWidget);

      await passarNaProva(tester, pedido);
      for (var amostra = 1; amostra <= 3; amostra++) {
        expect(find.text('Amostra $amostra de 3'), findsOneWidget);
        await emitir(tester, [rosto()]);
      }

      expect(find.text('Rosto cadastrado'), findsOneWidget);
      final salvo = (await repositorio.ler())!;
      expect(salvo.amostras, 3);
      expect(salvo.consentimentoEm.isAtSameMomentAs(agora), isTrue);
      expect(salvo.paraJson().keys, isNot(contains('imagem')));
      expect(gerador.chamadas, 3);
      // O histórico é só de check-ins: o cadastro não entra.
      expect(await historico.listar(), isEmpty);
    });
  });

  group('termo de consentimento', () {
    testWidgets('o botão só liga depois de marcar a caixa', (tester) async {
      await abrir(tester, const ConsentimentoPage());

      ButtonStyleButton continuar() => tester.widget<ButtonStyleButton>(
        find.ancestor(
          of: find.text('Concordo e continuar'),
          matching: find.byWidgetPredicate((w) => w is ButtonStyleButton),
        ),
      );
      expect(continuar().onPressed, isNull);
      expect(find.textContaining('art. 11, I'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.textContaining('não resiste a um vídeo'),
        100,
      );
      expect(find.textContaining('não resiste a um vídeo'), findsOneWidget);

      await tester.tap(find.byType(Checkbox));
      await tester.pump();
      expect(continuar().onPressed, isNotNull);
    });

    testWidgets('aceitar abre o cadastro com a data do aceite', (tester) async {
      // Sem o modelo, a tela do cadastro não cria o preview nativo.
      await abrir(
        tester,
        const ConsentimentoPage(),
        modelo: const ModeloAusente('assets/modelos/mobilefacenet.tflite'),
      );

      await tester.tap(find.byType(Checkbox));
      await tester.pump();
      await tester.tap(find.text('Concordo e continuar'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      expect(find.text('Cadastro do rosto'), findsOneWidget);
      expect(find.text('Termo de consentimento'), findsNothing);
      final pagina = tester.widget<FluxoBiometricoPage>(
        find.byType(FluxoBiometricoPage),
      );
      expect(pagina.pedido, PedidoDoFluxo.cadastro(agora));
    });
  });
}
