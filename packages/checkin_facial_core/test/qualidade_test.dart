import 'package:checkin_facial_core/checkin_facial_core.dart';
import 'package:test/test.dart';

const largura = 480.0;
const altura = 640.0;

/// Rosto bom com os limites padrão: 200 px de largura (0,42 da imagem), longe
/// das bordas e de frente.
Rosto rosto({
  double esquerda = 140,
  double topo = 200,
  double tamanho = 200,
  double anguloX = 0,
  double anguloY = 0,
  double anguloZ = 0,
}) => Rosto(
  esquerda: esquerda,
  topo: topo,
  direita: esquerda + tamanho,
  base: topo + tamanho,
  anguloX: anguloX,
  anguloY: anguloY,
  anguloZ: anguloZ,
);

FrameDeRostos frame(List<Rosto> rostos, {double? luz = 120}) => FrameDeRostos(
  larguraBruta: largura,
  alturaBruta: altura,
  rostos: rostos,
  luminanciaMedia: luz,
);

void main() {
  const limites = LimitesDeQualidade();

  List<MotivoRecusa> motivos(
    FrameDeRostos f, {
    bool permitirGiroLateral = false,
  }) => AvaliadorDeQualidade.motivosDoFrame(
    f,
    limites,
    permitirGiroLateral: permitirGiroLateral,
  );

  group('critérios de um frame', () {
    test('o rosto bom não tem motivo de recusa', () {
      expect(motivos(frame([rosto()])), isEmpty);
    });

    test('sem rosto', () {
      expect(motivos(frame([])), [MotivoRecusa.semRosto]);
    });

    test('mais de 1 rosto', () {
      expect(motivos(frame([rosto(), rosto(tamanho: 60, esquerda: 30)])), [
        MotivoRecusa.maisDeUmRosto,
      ]);
    });

    test('rosto pequeno: abaixo da fração mínima da largura', () {
      // 0,30 × 480 = 144 px.
      expect(motivos(frame([rosto(tamanho: 143)])), [
        MotivoRecusa.rostoPequeno,
      ]);
      expect(motivos(frame([rosto(tamanho: 145)])), isEmpty);
    });

    test('rosto cortado em cada borda', () {
      // Margem: 5% de 480 = 24 px no X; 5% de 640 = 32 px no Y.
      final cortados = [
        rosto(esquerda: 20),
        rosto(esquerda: largura - 200 - 20),
        rosto(topo: 30),
        rosto(topo: altura - 200 - 30),
        // O ML Kit pode dar uma caixa que passa da imagem.
        rosto(esquerda: -40),
      ];
      for (final r in cortados) {
        expect(motivos(frame([r])), [
          MotivoRecusa.rostoCortado,
        ], reason: 'esquerda ${r.esquerda}, topo ${r.topo}');
      }
      expect(motivos(frame([rosto(esquerda: 25, topo: 33)])), isEmpty);
    });

    test('cada ângulo tem o seu motivo, para os 2 lados', () {
      expect(motivos(frame([rosto(anguloY: 16)])), [MotivoRecusa.rostoVirado]);
      expect(motivos(frame([rosto(anguloY: -16)])), [MotivoRecusa.rostoVirado]);
      expect(motivos(frame([rosto(anguloZ: -16)])), [
        MotivoRecusa.cabecaInclinada,
      ]);
      expect(motivos(frame([rosto(anguloX: 21)])), [
        MotivoRecusa.rostoParaCimaOuParaBaixo,
      ]);
      // No limite exato, ainda passa.
      expect(
        motivos(frame([rosto(anguloY: 15, anguloZ: 15, anguloX: -20)])),
        isEmpty,
      );
    });

    test('o giro lateral liberado ignora só o ângulo Y', () {
      final virado = frame([rosto(anguloY: 35, anguloZ: 20)]);

      expect(motivos(virado, permitirGiroLateral: true), [
        MotivoRecusa.cabecaInclinada,
      ]);
    });

    test('pouca luz, com ou sem rosto', () {
      expect(motivos(frame([rosto()], luz: 59)), [MotivoRecusa.poucaLuz]);
      expect(motivos(frame([], luz: 10)), [
        MotivoRecusa.semRosto,
        MotivoRecusa.poucaLuz,
      ]);
      expect(motivos(frame([rosto()], luz: 60)), isEmpty);
    });

    test('sem a medida da luz, não recusa por luz', () {
      expect(motivos(frame([rosto()], luz: null)), isEmpty);
    });

    test('vários motivos vêm na ordem de prioridade', () {
      final ruim = frame([
        rosto(tamanho: 100, esquerda: 0, anguloY: 40, anguloX: -30),
        rosto(tamanho: 60, esquerda: 300),
      ], luz: 20);

      expect(motivos(ruim), [
        MotivoRecusa.maisDeUmRosto,
        MotivoRecusa.poucaLuz,
        MotivoRecusa.rostoPequeno,
        MotivoRecusa.rostoCortado,
        MotivoRecusa.rostoVirado,
        MotivoRecusa.rostoParaCimaOuParaBaixo,
      ]);
    });

    test('os limites são configuráveis', () {
      const exigente = LimitesDeQualidade(
        fracaoMinimaDoRosto: 0.5,
        anguloMaximoY: 5,
        luminanciaMinima: 130,
      );

      expect(
        AvaliadorDeQualidade.motivosDoFrame(
          frame([rosto(anguloY: 10)]),
          exigente,
        ),
        [
          MotivoRecusa.poucaLuz,
          MotivoRecusa.rostoPequeno,
          MotivoRecusa.rostoVirado,
        ],
      );
    });

    test('frame sem tamanho não quebra a conta', () {
      const vazio = FrameDeRostos(
        larguraBruta: 0,
        alturaBruta: 0,
        rostos: [
          Rosto(
            esquerda: 0,
            topo: 0,
            direita: 10,
            base: 10,
            anguloX: 0,
            anguloY: 0,
            anguloZ: 0,
          ),
        ],
      );

      expect(motivos(vazio), isEmpty);
    });
  });

  group('tamanho em pé (o Kotlin envia o buffer bruto)', () {
    // Buffer deitado, como o sensor entrega: 640x480. Em 90° e 270°, a
    // imagem em pé tem 480x640, o mesmo tamanho dos outros testes. A caixa
    // tem 150 px (0,31 de 480) e a base em 550 (abaixo de 608 = 640 - 5%).
    // Com o tamanho bruto, ela seria pequena (0,23 de 640) e cortada
    // embaixo (550 > 456 = 480 - 5%).
    final caixa = rosto(esquerda: 165, topo: 400, tamanho: 150);

    FrameDeRostos deitado(RotacaoDaImagem rotacao) => FrameDeRostos(
      larguraBruta: 640,
      alturaBruta: 480,
      rotacao: rotacao,
      rostos: [caixa],
      luminanciaMedia: 120,
    );

    test('rotação 90: mede com 480x640 e aprova o rosto', () {
      expect(motivos(deitado(RotacaoDaImagem.graus90)), isEmpty);
    });

    test('rotação 270 (frontal em pé): mede com 480x640 e aprova o rosto', () {
      expect(motivos(deitado(RotacaoDaImagem.graus270)), isEmpty);
    });

    test('sem rotação, o mesmo buffer fica deitado e recusa o rosto', () {
      expect(motivos(deitado(RotacaoDaImagem.graus0)), [
        MotivoRecusa.rostoPequeno,
        MotivoRecusa.rostoCortado,
      ]);
    });
  });

  group('estabilidade', () {
    late AvaliadorDeQualidade avaliador;

    setUp(() => avaliador = AvaliadorDeQualidade());

    test('começa recusado, sem rosto', () {
      expect(
        avaliador.resultado,
        isA<QualidadeRecusada>().having(
          (r) => r.principal,
          'principal',
          MotivoRecusa.semRosto,
        ),
      );
    });

    test('aprova só depois de N frames bons seguidos', () {
      final n = avaliador.limites.framesParaAprovar;
      for (var i = 1; i < n; i++) {
        expect(
          avaliador.avaliar(frame([rosto()])),
          isA<QualidadeRecusada>().having(
            (r) => r.framesBonsSeguidos,
            'framesBonsSeguidos',
            i,
          ),
        );
      }
      expect(avaliador.avaliar(frame([rosto()])), isA<QualidadeAprovada>());
    });

    test('enquanto estabiliza, mantém os motivos do último frame ruim', () {
      avaliador.avaliar(frame([rosto(tamanho: 100)]));

      final estabilizando = avaliador.avaliar(frame([rosto()]));
      expect(
        estabilizando,
        isA<QualidadeRecusada>()
            .having((r) => r.motivos, 'motivos', [MotivoRecusa.rostoPequeno])
            .having((r) => r.framesBonsSeguidos, 'framesBonsSeguidos', 1),
      );
    });

    test('1 frame ruim recusa na hora e zera a contagem', () {
      final n = avaliador.limites.framesParaAprovar;
      for (var i = 0; i < n; i++) {
        avaliador.avaliar(frame([rosto()]));
      }
      expect(avaliador.resultado, isA<QualidadeAprovada>());

      expect(
        avaliador.avaliar(frame([rosto()], luz: 10)),
        isA<QualidadeRecusada>().having((r) => r.motivos, 'motivos', [
          MotivoRecusa.poucaLuz,
        ]),
      );
      expect(avaliador.avaliar(frame([rosto()])), isA<QualidadeRecusada>());
    });

    test('um valor que oscila perto do limite nunca aprova (sem piscar)', () {
      for (var i = 0; i < 20; i++) {
        final tamanho = i.isEven ? 150.0 : 140.0;
        expect(
          avaliador.avaliar(frame([rosto(tamanho: tamanho)])),
          isA<QualidadeRecusada>(),
          reason: 'frame $i',
        );
      }
    });

    test('reiniciar pede todos os frames bons de novo', () {
      final n = avaliador.limites.framesParaAprovar;
      for (var i = 0; i < n; i++) {
        avaliador.avaliar(frame([rosto()]));
      }
      avaliador.reiniciar();

      expect(avaliador.resultado, isA<QualidadeRecusada>());
      expect(avaliador.avaliar(frame([rosto()])), isA<QualidadeRecusada>());
    });

    test('com framesParaAprovar = 1, aprova no primeiro frame bom', () {
      final rapido = AvaliadorDeQualidade(
        limites: const LimitesDeQualidade(framesParaAprovar: 1),
      );

      expect(rapido.avaliar(frame([rosto()])), isA<QualidadeAprovada>());
    });
  });
}
