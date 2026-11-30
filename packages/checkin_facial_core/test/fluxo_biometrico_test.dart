import 'dart:async';
import 'dart:math';
import 'dart:typed_data';

import 'package:checkin_facial_core/checkin_facial_core.dart';
import 'package:test/test.dart';

/// 1 frame bom basta: estes testes tratam do fluxo, não da estabilidade.
/// Um teste no fim usa os limites padrão.
const limites1 = LimitesDeQualidade(framesParaAprovar: 1);

Rosto rosto({
  double olhos = 0.95,
  double sorriso = 0.05,
  double anguloY = 0,
  int? id = 1,
}) => Rosto(
  esquerda: 140,
  topo: 200,
  direita: 340,
  base: 400,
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

final bom = frame([rosto()]);

/// Rostos que cumprem cada desafio (a mesma ideia dos testes da prova).
List<Rosto> rostosQueCumprem(Desafio desafio, {int? id = 1}) {
  final sinal = LimiaresProvaDeVida.sinalYParaEsquerda.toDouble();
  return switch (desafio) {
    Piscar() => [rosto(id: id), rosto(olhos: 0.05, id: id), rosto(id: id)],
    Sorrir() => List.filled(
      LimiaresProvaDeVida.framesComSorriso,
      rosto(sorriso: 0.95, id: id),
    ),
    VirarCabeca(lado: LadoCabeca.esquerda) => [
      rosto(anguloY: 35 * sinal, id: id),
    ],
    VirarCabeca(lado: LadoCabeca.direita) => [
      rosto(anguloY: -35 * sinal, id: id),
    ],
  };
}

RostoRecortado recorteDe(List<int> niveis) {
  const total = 112 * 112 * 3;
  final porBloco = total ~/ niveis.length;
  return RostoRecortado(
    rgb: Uint8List.fromList([
      for (var i = 0; i < total; i++)
        niveis[(i ~/ porBloco).clamp(0, niveis.length - 1)],
    ]),
    tamanho: 112,
  );
}

const pessoaA = [200, 50, 180, 60, 220, 40, 170, 90];
const pessoaAComRuido = [205, 47, 176, 66, 214, 45, 168, 95];
const pessoaB = [50, 200, 60, 180, 40, 220, 90, 170];

/// O desafio em andamento, ou `null` fora da prova.
Desafio? desafioAtual(FluxoBiometrico fluxo) => switch (fluxo.estado) {
  FluxoNaProvaDeVida(prova: DesafioEmAndamento(:final desafio)) => desafio,
  _ => null,
};

CapturaDoRosto capturaDe(
  List<int> pessoa, {
  FrameDeRostos? noFrame,
  bool semRecorte = false,
}) => CapturaDoRosto(
  frame: noFrame ?? bom,
  recorte: semRecorte ? null : recorteDe(pessoa),
);

void main() {
  late DateTime agora;
  late CapturadorDeRostoFake capturador;
  late GeradorDeEmbeddingFake gerador;
  late RepositorioDeCadastroFake repositorio;
  late List<EstadoDoFluxo> historico;
  final consentimentoEm = DateTime(2026, 11, 30, 9);

  setUp(() {
    agora = DateTime(2026, 11, 30, 10);
    capturador = CapturadorDeRostoFake();
    gerador = GeradorDeEmbeddingFake();
    repositorio = RepositorioDeCadastroFake();
    historico = [];
  });

  ProvaDeVida novaProva({LimitesDeQualidade limites = limites1}) => ProvaDeVida(
    random: Random(7),
    relogio: () => agora,
    qualidade: AvaliadorDeQualidade(limites: limites),
  );

  FluxoBiometrico ouvir(FluxoBiometrico fluxo) {
    fluxo.mudancas.listen(historico.add);
    addTearDown(fluxo.encerrar);
    return fluxo;
  }

  FluxoBiometrico checkin({
    ParametrosDaCaptura parametros = const ParametrosDaCaptura(),
    LimitesDeQualidade limites = limites1,
  }) => ouvir(
    FluxoBiometrico.checkin(
      prova: novaProva(limites: limites),
      capturador: capturador,
      gerador: gerador,
      repositorio: repositorio,
      parametros: parametros,
      limites: limites,
      relogio: () => agora,
    ),
  );

  FluxoBiometrico cadastro({
    ParametrosDaCaptura parametros = const ParametrosDaCaptura(),
    LimitesDeQualidade limites = limites1,
  }) => ouvir(
    FluxoBiometrico.cadastro(
      prova: novaProva(limites: limites),
      capturador: capturador,
      gerador: gerador,
      repositorio: repositorio,
      consentimentoEm: consentimentoEm,
      parametros: parametros,
      limites: limites,
      relogio: () => agora,
    ),
  );

  /// Faz a prova inteira. No fim, o fluxo espera a posição para a captura.
  void passarNaProva(
    FluxoBiometrico fluxo, {
    LimitesDeQualidade? limites,
    int? id = 1,
  }) {
    for (var i = 0; i < (limites ?? limites1).framesParaAprovar; i++) {
      fluxo.processar(frame([rosto(id: id)]));
    }
    for (
      var desafio = desafioAtual(fluxo);
      desafio != null;
      desafio = desafioAtual(fluxo)
    ) {
      for (final r in rostosQueCumprem(desafio, id: id)) {
        fluxo.processar(frame([r]));
      }
    }
    expect(fluxo.estado, isA<FluxoPosicionando>());
  }

  /// Manda 1 frame bom (a qualidade aprova) e espera a captura e o modelo.
  Future<void> capturar(FluxoBiometrico fluxo) async {
    fluxo.processar(bom);
    await pumpEventQueue();
  }

  /// Usa outro gerador fake (mesmo modelo), para não contar as chamadas.
  Future<void> cadastrarPessoaA() async {
    final pessoa = await GeradorDeEmbeddingFake().gerar(recorteDe(pessoaA));
    await repositorio.salvar(
      Cadastro.dasAmostras(
        [pessoa],
        idDoModelo: GeradorDeEmbeddingFake().idDoModelo,
        criadoEm: agora,
        consentimentoEm: consentimentoEm,
      ),
    );
  }

  group('check-in', () {
    test('qualidade → prova → posição → captura → mesma pessoa', () async {
      await cadastrarPessoaA();
      capturador.responder(capturaDe(pessoaAComRuido));
      final fluxo = checkin();

      expect(fluxo.estado, isA<FluxoNaProvaDeVida>());
      passarNaProva(fluxo);
      // Logo depois da prova, a tela pede para olhar de frente.
      expect(
        fluxo.estado,
        isA<FluxoPosicionando>()
            .having(
              (e) => e.qualidade.principal,
              'motivo',
              MotivoRecusa.rostoVirado,
            )
            .having((e) => e.total, 'total', 1),
      );

      fluxo.processar(bom);
      expect(fluxo.estado, isA<FluxoCapturando>());
      await pumpEventQueue();

      expect(
        fluxo.estado,
        isA<FluxoComparado>().having(
          (e) => e.resultado,
          'resultado',
          isA<MesmaPessoa>().having(
            (r) => r.similaridade,
            'similaridade',
            greaterThan(0.99),
          ),
        ),
      );
      // O pedido leva o tamanho e o gabarito do modelo.
      expect(capturador.pedidos.single.tamanho, 112);
      expect(capturador.pedidos.single.gabarito, GabaritoDosOlhos.arcFace);
      expect(historico.map((e) => e.runtimeType).toSet(), {
        FluxoNaProvaDeVida,
        FluxoPosicionando,
        FluxoCapturando,
        FluxoComparado,
      });
    });

    test('outra pessoa', () async {
      await cadastrarPessoaA();
      capturador.responder(capturaDe(pessoaB));
      final fluxo = checkin();

      passarNaProva(fluxo);
      await capturar(fluxo);

      expect(
        (fluxo.estado as FluxoComparado).resultado,
        isA<OutraPessoa>().having((r) => r.limiar, 'limiar', 0.5),
      );
    });

    test('sem cadastro, a comparação fica indisponível', () async {
      capturador.responder(capturaDe(pessoaA));
      final fluxo = checkin();

      passarNaProva(fluxo);
      await capturar(fluxo);

      expect(
        (fluxo.estado as FluxoComparado).resultado,
        isA<ComparacaoIndisponivel>().having(
          (r) => r.motivo,
          'motivo',
          MotivoDaIndisponibilidade.semCadastro,
        ),
      );
    });

    test(
      'cadastro de outro modelo: indisponível, e não outra pessoa',
      () async {
        await cadastrarPessoaA();
        gerador = GeradorDeEmbeddingFake(idDoModelo: 'fake-v2');
        capturador.responder(capturaDe(pessoaA));
        final fluxo = checkin();

        passarNaProva(fluxo);
        await capturar(fluxo);

        expect(
          (fluxo.estado as FluxoComparado).resultado,
          isA<ComparacaoIndisponivel>().having(
            (r) => r.motivo,
            'motivo',
            MotivoDaIndisponibilidade.modeloDiferente,
          ),
        );
      },
    );

    test('a falha do modelo vira indisponível no check-in', () async {
      await cadastrarPessoaA();
      gerador.falha = StateError('interpretador fechado');
      capturador.responder(capturaDe(pessoaA));
      final fluxo = checkin();

      passarNaProva(fluxo);
      await capturar(fluxo);

      expect(
        (fluxo.estado as FluxoComparado).resultado,
        isA<ComparacaoIndisponivel>().having(
          (r) => r.motivo,
          'motivo',
          MotivoDaIndisponibilidade.falhaNoModelo,
        ),
      );
    });
  });

  group('cadastro', () {
    test('3 amostras viram 1 vetor médio, com o consentimento', () async {
      for (final p in [pessoaA, pessoaAComRuido, pessoaA]) {
        capturador.responder(capturaDe(p));
      }
      final fluxo = cadastro();

      passarNaProva(fluxo);
      for (var amostra = 1; amostra <= 3; amostra++) {
        expect(
          fluxo.estado,
          isA<FluxoPosicionando>()
              .having((e) => e.amostra, 'amostra', amostra)
              .having((e) => e.total, 'total', 3),
        );
        await capturar(fluxo);
      }

      final salvo = await repositorio.ler();
      expect(fluxo.estado, isA<FluxoCadastrado>());
      expect(salvo!.amostras, 3);
      // O JSON grava em UTC: o instante é o mesmo.
      expect(salvo.consentimentoEm.isAtSameMomentAs(consentimentoEm), isTrue);
      expect(salvo.idDoModelo, gerador.idDoModelo);
      expect(salvo.embedding.norma, closeTo(1, 1e-9));
      expect(gerador.chamadas, 3);
    });

    test('amostras diferentes entre si: recusa e não grava', () async {
      for (final p in [pessoaA, pessoaA, pessoaB]) {
        capturador.responder(capturaDe(p));
      }
      final fluxo = cadastro();

      passarNaProva(fluxo);
      for (var i = 0; i < 3; i++) {
        await capturar(fluxo);
      }

      expect(
        fluxo.estado,
        isA<FluxoFalhou>().having(
          (e) => e.motivo,
          'motivo',
          MotivoDaFalha.cadastroInconsistente,
        ),
      );
      expect(await repositorio.ler(), isNull);
    });

    test('a falha ao gravar e a falha do modelo param o cadastro', () async {
      repositorio.falhaAoSalvar = StateError('Keystore indisponível');
      capturador.responder(capturaDe(pessoaA));
      final fluxo = cadastro(
        parametros: const ParametrosDaCaptura(amostrasNoCadastro: 1),
      );
      passarNaProva(fluxo);
      await capturar(fluxo);
      expect((fluxo.estado as FluxoFalhou).motivo, MotivoDaFalha.falhaAoSalvar);

      gerador.falha = StateError('modelo');
      capturador.responder(capturaDe(pessoaA));
      final outro = cadastro();
      passarNaProva(outro);
      await capturar(outro);
      expect((outro.estado as FluxoFalhou).motivo, MotivoDaFalha.falhaNoModelo);
    });

    test(
      'entre as amostras, a qualidade pede os frames estáveis de novo',
      () async {
        const padrao = LimitesDeQualidade();
        for (var i = 0; i < 3; i++) {
          capturador.responder(capturaDe(pessoaA));
        }
        final fluxo = cadastro(limites: padrao);
        passarNaProva(fluxo, limites: padrao);

        for (var amostra = 1; amostra <= 3; amostra++) {
          for (var i = 1; i < padrao.framesParaAprovar; i++) {
            fluxo.processar(bom);
            expect(fluxo.estado, isA<FluxoPosicionando>());
          }
          await capturar(fluxo);
        }

        expect(fluxo.estado, isA<FluxoCadastrado>());
        expect(capturador.pedidos, hasLength(3));
      },
    );
  });

  group('segurança entre as etapas', () {
    test('a prova reprovada encerra o fluxo com o motivo da prova', () {
      final fluxo = checkin();
      fluxo.processar(bom);
      fluxo.processar(frame([rosto(id: 9)]));

      expect(
        fluxo.estado,
        isA<FluxoFalhou>()
            .having(
              (e) => e.motivo,
              'motivo',
              MotivoDaFalha.provaDeVidaReprovada,
            )
            .having(
              (e) => e.reprovacao,
              'reprovação',
              MotivoReprovacao.rostoTrocado,
            ),
      );
    });

    test('depois da prova, 2 rostos ou outro ID encerram o fluxo', () {
      final fluxo = checkin();
      passarNaProva(fluxo);
      fluxo.processar(frame([rosto(), rosto(id: 2)]));
      expect((fluxo.estado as FluxoFalhou).motivo, MotivoDaFalha.maisDeUmRosto);

      final outro = checkin();
      passarNaProva(outro);
      outro.processar(frame([rosto(id: 5)]));
      expect((outro.estado as FluxoFalhou).motivo, MotivoDaFalha.rostoTrocado);
    });

    test('o frame da captura com outro ID encerra o fluxo', () async {
      await cadastrarPessoaA();
      capturador.responder(capturaDe(pessoaA, noFrame: frame([rosto(id: 3)])));
      final fluxo = checkin();

      passarNaProva(fluxo);
      await capturar(fluxo);

      expect((fluxo.estado as FluxoFalhou).motivo, MotivoDaFalha.rostoTrocado);
      expect(gerador.chamadas, 0);
    });

    test('sem ID do ML Kit, a troca de rosto não é verificada', () async {
      await cadastrarPessoaA();
      capturador.responder(
        capturaDe(pessoaA, noFrame: frame([rosto(id: null)])),
      );
      final fluxo = checkin();
      passarNaProva(fluxo, id: null);

      fluxo.processar(frame([rosto(id: null)]));
      await pumpEventQueue();

      expect((fluxo.estado as FluxoComparado).resultado, isA<MesmaPessoa>());
    });

    test('o prazo da captura vence sem frames', () {
      final fluxo = checkin();
      passarNaProva(fluxo);

      agora = agora.add(const Duration(seconds: 14));
      expect(fluxo.verificarPrazo(), isA<FluxoPosicionando>());

      agora = agora.add(const Duration(seconds: 1));
      expect(
        (fluxo.verificarPrazo() as FluxoFalhou).motivo,
        MotivoDaFalha.tempoEsgotado,
      );
    });
  });

  group('capturas ruins', () {
    test(
      'sem os olhos, volta a posicionar e pede para olhar de frente',
      () async {
        capturador.responder(capturaDe(pessoaA, semRecorte: true));
        final fluxo = checkin();

        passarNaProva(fluxo);
        await capturar(fluxo);

        expect(
          fluxo.estado,
          isA<FluxoPosicionando>().having(
            (e) => e.qualidade.principal,
            'motivo',
            MotivoRecusa.rostoVirado,
          ),
        );
        expect(gerador.chamadas, 0);
      },
    );

    test('o frame da captura passa de novo pela qualidade', () async {
      capturador.responder(
        capturaDe(pessoaA, noFrame: frame([rosto()], luz: 20)),
      );
      final fluxo = checkin();

      passarNaProva(fluxo);
      await capturar(fluxo);

      expect(
        (fluxo.estado as FluxoPosicionando).qualidade.principal,
        MotivoRecusa.poucaLuz,
      );
    });

    test(
      'a falha do nativo e o tempo esgotado contam como tentativas',
      () async {
        final nuncaResponde = Completer<CapturaDoRosto>();
        capturador
          ..responder(const FalhaNaCaptura('analise-pausada'))
          ..responder(nuncaResponde);
        final fluxo = checkin(
          parametros: const ParametrosDaCaptura(
            tentativas: 2,
            tempoMaximoPorCaptura: Duration(milliseconds: 10),
          ),
        );

        passarNaProva(fluxo);
        await capturar(fluxo);
        expect(fluxo.estado, isA<FluxoPosicionando>());

        fluxo.processar(bom);
        await Future<void>.delayed(const Duration(milliseconds: 30));
        expect(
          (fluxo.estado as FluxoFalhou).motivo,
          MotivoDaFalha.capturaFalhou,
        );
      },
    );

    test('encerrar descarta a resposta que chega depois', () async {
      final atrasada = Completer<CapturaDoRosto>();
      capturador.responder(atrasada);
      final fluxo = checkin();

      passarNaProva(fluxo);
      fluxo.processar(bom);
      expect(fluxo.estado, isA<FluxoCapturando>());

      await fluxo.encerrar();
      atrasada.complete(capturaDe(pessoaA));
      await pumpEventQueue();

      expect(fluxo.estado, isA<FluxoCapturando>());
      expect(gerador.chamadas, 0);
    });
  });
}
