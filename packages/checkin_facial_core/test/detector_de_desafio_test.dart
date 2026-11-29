import 'package:checkin_facial_core/checkin_facial_core.dart';
import 'package:test/test.dart';

Rosto rosto({
  double? olhoEsquerdo = 0.95,
  double? olhoDireito = 0.95,
  double? sorriso = 0.05,
  double anguloY = 0,
}) => Rosto(
  esquerda: 0,
  topo: 0,
  direita: 100,
  base: 100,
  anguloX: 0,
  anguloY: anguloY,
  anguloZ: 0,
  probabilidadeSorriso: sorriso,
  probabilidadeOlhoEsquerdoAberto: olhoEsquerdo,
  probabilidadeOlhoDireitoAberto: olhoDireito,
);

/// Passa os rostos pelo detector e devolve o resultado de cada um.
List<bool> processar(DetectorDeDesafio detector, List<Rosto> rostos) => [
  for (final r in rostos) detector.processar(r),
];

void main() {
  test('a fábrica cria o detector certo para cada desafio', () {
    expect(DetectorDeDesafio.para(const Piscar()), isA<DetectorDePiscada>());
    expect(DetectorDeDesafio.para(const Sorrir()), isA<DetectorDeSorriso>());
    expect(
      DetectorDeDesafio.para(const VirarCabeca(LadoCabeca.direita)),
      isA<DetectorDeVirada>().having((d) => d.lado, 'lado', LadoCabeca.direita),
    );
  });

  group('piscar', () {
    final aberto = rosto();
    final fechado = rosto(olhoEsquerdo: 0.05, olhoDireito: 0.1);

    test('abertos → fechados → abertos conclui', () {
      expect(processar(DetectorDePiscada(), [aberto, fechado, aberto]), [
        false,
        false,
        true,
      ]);
    });

    test(
      'começar com os olhos fechados não conta (foto de olhos fechados)',
      () {
        final detector = DetectorDePiscada();

        expect(processar(detector, [fechado, aberto]), [false, false]);
        // Agora a sequência começa de verdade.
        expect(processar(detector, [fechado, aberto]), [false, true]);
      },
    );

    test('olhos sempre abertos nunca concluem (foto de olhos abertos)', () {
      expect(
        processar(DetectorDePiscada(), List.filled(30, aberto)),
        everyElement(isFalse),
      );
    });

    test('um olho só fechado não conta como piscada', () {
      final piscadela = rosto(olhoEsquerdo: 0.05, olhoDireito: 0.95);

      expect(processar(DetectorDePiscada(), [aberto, piscadela, aberto]), [
        false,
        false,
        false,
      ]);
    });

    test('valores no meio (histerese) não mudam a fase', () {
      final meio = rosto(olhoEsquerdo: 0.5, olhoDireito: 0.5);

      expect(processar(DetectorDePiscada(), [aberto, meio, aberto, meio]), [
        false,
        false,
        false,
        false,
      ]);
    });

    test('probabilidade nula é ignorada e não volta a fase', () {
      final semDado = rosto(olhoEsquerdo: null, olhoDireito: 0.05);

      expect(
        processar(DetectorDePiscada(), [
          aberto,
          semDado,
          fechado,
          semDado,
          aberto,
        ]),
        [false, false, false, false, true],
      );
    });
  });

  group('sorrir', () {
    final sorrindo = rosto(sorriso: 0.95);
    final neutro = rosto(sorriso: 0.1);

    test('conclui com os frames seguidos acima do limiar', () {
      final resultado = processar(
        DetectorDeSorriso(),
        List.filled(LimiaresProvaDeVida.framesComSorriso, sorrindo),
      );

      expect(resultado.last, isTrue);
      expect(resultado.take(resultado.length - 1), everyElement(isFalse));
    });

    test('um frame neutro no meio zera a contagem', () {
      final detector = DetectorDeSorriso();

      expect(
        processar(detector, [sorrindo, sorrindo, neutro]),
        everyElement(isFalse),
      );
      expect(processar(detector, [sorrindo, sorrindo]), everyElement(isFalse));
      expect(detector.processar(sorrindo), isTrue);
    });

    test('probabilidade nula zera a contagem', () {
      final detector = DetectorDeSorriso();

      expect(
        processar(detector, [
          sorrindo,
          sorrindo,
          rosto(sorriso: null),
          sorrindo,
        ]),
        everyElement(isFalse),
      );
    });

    test('o valor exato do limiar não conta (precisa passar)', () {
      final noLimiar = rosto(sorriso: LimiaresProvaDeVida.sorriso);

      expect(
        processar(DetectorDeSorriso(), List.filled(10, noLimiar)),
        everyElement(isFalse),
      );
    });
  });

  group('virar a cabeça', () {
    final sinal = LimiaresProvaDeVida.sinalYParaEsquerda.toDouble();
    final paraEsquerda = rosto(anguloY: 30 * sinal);
    final paraDireita = rosto(anguloY: -30 * sinal);
    final deFrente = rosto(anguloY: 5);
    final quase = rosto(anguloY: 20 * sinal);

    test('esquerda: só o lado pedido passa do limiar', () {
      final detector = DetectorDeVirada(LadoCabeca.esquerda);

      expect(
        processar(detector, [deFrente, quase, paraDireita]),
        everyElement(isFalse),
      );
      expect(detector.processar(paraEsquerda), isTrue);
    });

    test('direita: só o lado pedido passa do limiar', () {
      final detector = DetectorDeVirada(LadoCabeca.direita);

      expect(
        processar(detector, [deFrente, paraEsquerda]),
        everyElement(isFalse),
      );
      expect(detector.processar(paraDireita), isTrue);
    });
  });
}
