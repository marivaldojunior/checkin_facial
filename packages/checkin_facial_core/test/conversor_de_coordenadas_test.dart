import 'package:checkin_facial_core/checkin_facial_core.dart';
import 'package:test/test.dart';

/// Os 4 cantos de uma tela ou de uma imagem.
enum Canto {
  superiorEsquerdo,
  superiorDireito,
  inferiorDireito,
  inferiorEsquerdo;

  /// O espelho horizontal troca a esquerda com a direita.
  Canto get espelhado => switch (this) {
    superiorEsquerdo => superiorDireito,
    superiorDireito => superiorEsquerdo,
    inferiorDireito => inferiorEsquerdo,
    inferiorEsquerdo => inferiorDireito,
  };

  Ponto em(Retangulo r) => switch (this) {
    superiorEsquerdo => Ponto(r.esquerda, r.topo),
    superiorDireito => Ponto(r.direita, r.topo),
    inferiorDireito => Ponto(r.direita, r.base),
    inferiorEsquerdo => Ponto(r.esquerda, r.base),
  };
}

/// Para onde vai cada canto do buffer bruto, sem espelho. A ordem dos cantos
/// brutos é: (0,0), (L,0), (L,A), (0,A).
///
/// A tabela foi escrita à mão, olhando um giro horário de uma folha de
/// papel: ela é a referência independente do código.
const _destinoDosCantosBrutos = {
  RotacaoDaImagem.graus0: [
    Canto.superiorEsquerdo,
    Canto.superiorDireito,
    Canto.inferiorDireito,
    Canto.inferiorEsquerdo,
  ],
  // 90° horário: o topo do buffer vira o lado direito.
  RotacaoDaImagem.graus90: [
    Canto.superiorDireito,
    Canto.inferiorDireito,
    Canto.inferiorEsquerdo,
    Canto.superiorEsquerdo,
  ],
  RotacaoDaImagem.graus180: [
    Canto.inferiorDireito,
    Canto.inferiorEsquerdo,
    Canto.superiorEsquerdo,
    Canto.superiorDireito,
  ],
  // 270° horário: o topo do buffer vira o lado esquerdo.
  RotacaoDaImagem.graus270: [
    Canto.inferiorEsquerdo,
    Canto.superiorEsquerdo,
    Canto.superiorDireito,
    Canto.inferiorDireito,
  ],
};

/// Buffer 4:3 deitado, como o sensor entrega.
const _larguraBruta = 400.0;
const _alturaBruta = 300.0;

const _cantosBrutos = [
  Ponto(0, 0),
  Ponto(_larguraBruta, 0),
  Ponto(_larguraBruta, _alturaBruta),
  Ponto(0, _alturaBruta),
];

/// Tela com a mesma proporção da imagem em pé, com escala 2. Em 90° e 270° a
/// tela fica em pé (600x800); em 0° e 180°, deitada (800x600).
Retangulo _telaDeMesmaProporcao(RotacaoDaImagem rotacao) => rotacao.trocaLados
    ? const Retangulo(0, 0, 600, 800)
    : const Retangulo(0, 0, 800, 600);

ConversorDeCoordenadas _conversor({
  required RotacaoDaImagem rotacao,
  required bool espelhar,
  required ModoDeEscala modo,
  required Retangulo tela,
}) => ConversorDeCoordenadas(
  larguraBruta: _larguraBruta,
  alturaBruta: _alturaBruta,
  larguraTela: tela.largura,
  alturaTela: tela.altura,
  rotacao: rotacao,
  espelhar: espelhar,
  modo: modo,
);

Matcher _pertoDe(Ponto esperado) => isA<Ponto>()
    .having((p) => p.x, 'x', closeTo(esperado.x, 1e-9))
    .having((p) => p.y, 'y', closeTo(esperado.y, 1e-9));

Matcher _retanguloPertoDe(Retangulo esperado) => isA<Retangulo>()
    .having((r) => r.esquerda, 'esquerda', closeTo(esperado.esquerda, 1e-9))
    .having((r) => r.topo, 'topo', closeTo(esperado.topo, 1e-9))
    .having((r) => r.largura, 'largura', closeTo(esperado.largura, 1e-9))
    .having((r) => r.altura, 'altura', closeTo(esperado.altura, 1e-9));

void main() {
  group('cantos do buffer bruto → cantos da tela (mesma proporção)', () {
    // 4 rotações × 2 espelhos × 2 modos = 16 casos. Com a mesma proporção,
    // FILL e FIT dão o mesmo resultado: cada canto da imagem cai exatamente
    // num canto da tela.
    for (final rotacao in RotacaoDaImagem.values) {
      for (final espelhar in [false, true]) {
        for (final modo in ModoDeEscala.values) {
          test('${rotacao.graus}°, espelho: $espelhar, ${modo.name}', () {
            final tela = _telaDeMesmaProporcao(rotacao);
            final conversor = _conversor(
              rotacao: rotacao,
              espelhar: espelhar,
              modo: modo,
              tela: tela,
            );

            for (var i = 0; i < 4; i++) {
              final semEspelho = _destinoDosCantosBrutos[rotacao]![i];
              final canto = espelhar ? semEspelho.espelhado : semEspelho;
              expect(
                conversor.pontoBrutoParaTela(_cantosBrutos[i]),
                _pertoDe(canto.em(tela)),
                reason: 'canto bruto ${_cantosBrutos[i]} → ${canto.name}',
              );
            }
          });
        }
      }
    }
  });

  group('tela com outra proporção (crop e letterbox)', () {
    // Tela em pé e estreita: 300x800.
    const tela = Retangulo(0, 0, 300, 800);

    for (final rotacao in RotacaoDaImagem.values) {
      for (final espelhar in [false, true]) {
        final nome = '${rotacao.graus}°, espelho: $espelhar';

        test('$nome: FIT_CENTER põe os cantos na borda da área visível', () {
          final conversor = _conversor(
            rotacao: rotacao,
            espelhar: espelhar,
            modo: ModoDeEscala.ajustarCentro,
            tela: tela,
          );
          final area = conversor.areaDaImagemNaTela;

          for (var i = 0; i < 4; i++) {
            final semEspelho = _destinoDosCantosBrutos[rotacao]![i];
            final canto = espelhar ? semEspelho.espelhado : semEspelho;
            final naTela = conversor.pontoBrutoParaTela(_cantosBrutos[i]);
            expect(naTela, _pertoDe(canto.em(area)));
            // Em FIT, nenhum canto sai da tela.
            expect(naTela.x, inInclusiveRange(0, tela.largura));
            expect(naTela.y, inInclusiveRange(0, tela.altura));
          }
        });

        test('$nome: FILL_CENTER corta os lados e o centro não se move', () {
          final conversor = _conversor(
            rotacao: rotacao,
            espelhar: espelhar,
            modo: ModoDeEscala.preencherCentro,
            tela: tela,
          );

          // A imagem cobre a altura e passa dos 2 lados da tela.
          final area = conversor.areaDaImagemNaTela;
          expect(area.topo, closeTo(0, 1e-9));
          expect(area.base, closeTo(800, 1e-9));
          expect(area.esquerda, lessThan(0));
          expect(area.direita, greaterThan(300));
          // Todos os cantos ficam fora da tela, nas laterais.
          for (final canto in _cantosBrutos) {
            final x = conversor.pontoBrutoParaTela(canto).x;
            expect(x < 0 || x > 300, isTrue, reason: '$canto → x = $x');
          }
          // O centro da imagem sempre cai no centro da tela.
          expect(
            conversor.pontoBrutoParaTela(
              const Ponto(_larguraBruta / 2, _alturaBruta / 2),
            ),
            _pertoDe(const Ponto(150, 400)),
          );
        });

        test('$nome: uma caixa na faixa cortada fica fora da tela em FILL '
            'e aparece em FIT', () {
          final fill = _conversor(
            rotacao: rotacao,
            espelhar: espelhar,
            modo: ModoDeEscala.preencherCentro,
            tela: tela,
          );
          final fit = _conversor(
            rotacao: rotacao,
            espelhar: espelhar,
            modo: ModoDeEscala.ajustarCentro,
            tela: tela,
          );
          // Faixa de 10% na borda esquerda da imagem em pé (referencial do
          // ML Kit), no meio da altura.
          final caixa = Retangulo(
            0,
            fill.alturaEmPe / 2,
            fill.larguraEmPe * 0.1,
            10,
          );

          final naTelaFill = fill.paraTela(caixa);
          expect(fill.visivel(naTelaFill), isFalse);
          // Com espelho, a caixa sai pelo lado direito; sem espelho, pelo
          // esquerdo.
          if (espelhar) {
            expect(naTelaFill.esquerda, greaterThanOrEqualTo(300));
          } else {
            expect(naTelaFill.direita, lessThanOrEqualTo(0));
          }

          expect(fit.visivel(fit.paraTela(caixa)), isTrue);
        });
      }
    }

    test('valores exatos em 90°: FIT tem faixas, FILL tem crop', () {
      final fit = _conversor(
        rotacao: RotacaoDaImagem.graus90,
        espelhar: false,
        modo: ModoDeEscala.ajustarCentro,
        tela: tela,
      );
      final fill = _conversor(
        rotacao: RotacaoDaImagem.graus90,
        espelhar: false,
        modo: ModoDeEscala.preencherCentro,
        tela: tela,
      );

      // Em pé: 300x400. FIT: escala 1, faixas de 200 em cima e embaixo.
      expect(fit.escala, 1);
      expect(fit.areaDaImagemNaTela, const Retangulo(0, 200, 300, 400));
      // FILL: escala 2, imagem 600x800, 150 px cortados de cada lado.
      expect(fill.escala, 2);
      expect(fill.deslocamentoX, -150);
      expect(fill.areaDaImagemNaTela, const Retangulo(-150, 0, 600, 800));
    });
  });

  group('caixas', () {
    test('a caixa bruta gira e troca a largura com a altura em 90°', () {
      const conversor = ConversorDeCoordenadas(
        larguraBruta: 400,
        alturaBruta: 300,
        larguraTela: 300,
        alturaTela: 400,
        rotacao: RotacaoDaImagem.graus90,
      );

      // Faixa no topo do buffer (40 px de altura) vira a faixa da direita.
      expect(
        conversor.retanguloBrutoParaTela(const Retangulo(0, 0, 400, 40)),
        const Retangulo(260, 0, 40, 400),
      );
    });

    test('o espelho em 90° fica no eixo X da tela, não no do buffer', () {
      const conversor = ConversorDeCoordenadas(
        larguraBruta: 400,
        alturaBruta: 300,
        larguraTela: 300,
        alturaTela: 400,
        rotacao: RotacaoDaImagem.graus90,
        espelhar: true,
      );

      // A mesma faixa do topo do buffer vai para a esquerda. Se o código
      // espelhasse o X do buffer, ela continuaria na direita e trocaria o
      // topo com a base.
      expect(
        conversor.retanguloBrutoParaTela(const Retangulo(0, 0, 400, 40)),
        const Retangulo(0, 0, 40, 400),
      );
    });

    test('caixa do ML Kit (em pé) com espelho mantém o tamanho', () {
      const conversor = ConversorDeCoordenadas(
        larguraBruta: 100,
        alturaBruta: 100,
        larguraTela: 100,
        alturaTela: 100,
        espelhar: true,
      );

      expect(
        conversor.paraTela(const Retangulo(0, 0, 20, 10)),
        const Retangulo(80, 0, 20, 10),
      );
    });

    test('exemplo da documentação: frontal em pé, tela mais alta', () {
      const conversor = ConversorDeCoordenadas(
        larguraBruta: 640,
        alturaBruta: 480,
        larguraTela: 400,
        alturaTela: 900,
        rotacao: RotacaoDaImagem.graus270,
      );

      expect(conversor.larguraEmPe, 480);
      expect(conversor.alturaEmPe, 640);
      expect(conversor.escala, closeTo(1.40625, 1e-9));
      expect(conversor.deslocamentoX, closeTo(-137.5, 1e-9));
      expect(conversor.deslocamentoY, 0);
      expect(
        conversor.paraTela(const Retangulo(240, 320, 0, 0)),
        _retanguloPertoDe(const Retangulo(200, 450, 0, 0)),
      );
    });

    test('mesma proporção: só escala, sem deslocamento', () {
      const conversor = ConversorDeCoordenadas(
        larguraBruta: 480,
        alturaBruta: 640,
        larguraTela: 960,
        alturaTela: 1280,
      );

      expect(conversor.escala, 2);
      expect(
        conversor.paraTela(const Retangulo(10, 20, 30, 40)),
        const Retangulo(20, 40, 60, 80),
      );
    });
  });

  group('contornos do rosto', () {
    // Contorno em pé de um rosto 4:3 deitado em 270° (frontal, celular em
    // pé): a imagem em pé tem 300x400.
    const contorno = [Ponto(100, 100), Ponto(200, 100), Ponto(150, 250)];
    const caixa = Retangulo(100, 100, 100, 150);

    test('cada ponto do contorno usa a mesma conta da caixa', () {
      for (final rotacao in RotacaoDaImagem.values) {
        for (final espelhar in [false, true]) {
          final conversor = _conversor(
            rotacao: rotacao,
            espelhar: espelhar,
            modo: ModoDeEscala.preencherCentro,
            tela: const Retangulo(0, 0, 300, 800),
          );

          final naTela = conversor.contornoParaTela(contorno);
          final caixaNaTela = conversor.paraTela(caixa);
          for (var i = 0; i < contorno.length; i++) {
            expect(
              naTela[i],
              _pertoDe(conversor.pontoEmPeParaTela(contorno[i])),
            );
            // O contorno fica dentro da caixa convertida: os 2 continuam
            // alinhados em qualquer rotação e com o espelho.
            expect(
              naTela[i].x,
              inInclusiveRange(
                caixaNaTela.esquerda - 1e-9,
                caixaNaTela.direita + 1e-9,
              ),
            );
            expect(
              naTela[i].y,
              inInclusiveRange(
                caixaNaTela.topo - 1e-9,
                caixaNaTela.base + 1e-9,
              ),
            );
          }
        }
      }
    });

    test('frontal em pé: o espelho troca a esquerda com a direita do '
        'contorno, e o queixo continua embaixo', () {
      const conversor = ConversorDeCoordenadas(
        larguraBruta: 400,
        alturaBruta: 300,
        larguraTela: 300,
        alturaTela: 400,
        rotacao: RotacaoDaImagem.graus270,
        espelhar: true,
      );

      // Em pé: 300x400, a mesma da tela, escala 1. Só o espelho age.
      expect(conversor.contornoParaTela(contorno), [
        const Ponto(200, 100),
        const Ponto(100, 100),
        const Ponto(150, 250),
      ]);
    });

    test('um contorno vazio continua vazio', () {
      const conversor = ConversorDeCoordenadas(
        larguraBruta: 1,
        alturaBruta: 1,
        larguraTela: 1,
        alturaTela: 1,
      );

      expect(conversor.contornoParaTela(const []), isEmpty);
    });
  });

  test('o exemplo do MlKitAnalyzer: em 90°, o (0, 0) em pé é o pixel '
      '(0, altura) do buffer', () {
    const conversor = ConversorDeCoordenadas(
      larguraBruta: 400,
      alturaBruta: 300,
      larguraTela: 300,
      alturaTela: 400,
      rotacao: RotacaoDaImagem.graus90,
    );

    expect(
      conversor.pontoBrutoParaEmPe(const Ponto(0, 300)),
      const Ponto(0, 0),
    );
  });

  group('paraFrame', () {
    test('a lente do frame decide o espelho', () {
      const frontal = FrameDeRostos(
        larguraBruta: 400,
        alturaBruta: 300,
        rotacao: RotacaoDaImagem.graus270,
        rostos: [],
      );
      const traseira = FrameDeRostos(
        larguraBruta: 400,
        alturaBruta: 300,
        rotacao: RotacaoDaImagem.graus90,
        lente: LenteDaCamera.traseira,
        rostos: [],
      );

      final conversorFrontal = ConversorDeCoordenadas.paraFrame(
        frontal,
        larguraTela: 300,
        alturaTela: 400,
      );
      final conversorTraseira = ConversorDeCoordenadas.paraFrame(
        traseira,
        larguraTela: 300,
        alturaTela: 400,
        modo: ModoDeEscala.ajustarCentro,
      );

      expect(conversorFrontal.espelhar, isTrue);
      expect(conversorFrontal.rotacao, RotacaoDaImagem.graus270);
      expect(conversorFrontal.modo, ModoDeEscala.preencherCentro);
      expect(conversorTraseira.espelhar, isFalse);
      expect(conversorTraseira.modo, ModoDeEscala.ajustarCentro);
    });
  });

  group('RotacaoDaImagem.deGraus', () {
    const casos = {
      0: RotacaoDaImagem.graus0,
      90: RotacaoDaImagem.graus90,
      180: RotacaoDaImagem.graus180,
      270: RotacaoDaImagem.graus270,
      360: RotacaoDaImagem.graus0,
      -90: RotacaoDaImagem.graus270,
      450: RotacaoDaImagem.graus90,
    };
    for (final MapEntry(key: graus, value: esperada) in casos.entries) {
      test('$graus → ${esperada.graus}', () {
        expect(RotacaoDaImagem.deGraus(graus), esperada);
      });
    }

    test('um valor que não é múltiplo de 90 é um erro', () {
      expect(() => RotacaoDaImagem.deGraus(45), throwsArgumentError);
    });
  });

  test('só a lente frontal espelha o preview', () {
    expect(LenteDaCamera.frontal.espelhaPreview, isTrue);
    expect(LenteDaCamera.traseira.espelhaPreview, isFalse);
  });
}
