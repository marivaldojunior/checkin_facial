import 'dart:math';

import 'package:checkin_facial_core/checkin_facial_core.dart';
import 'package:test/test.dart';

/// Rosto sintético: por padrão, de frente, olhos abertos e sem sorriso.
Rosto rosto({
  double olhoEsquerdo = 0.95,
  double olhoDireito = 0.95,
  double? sorriso = 0.05,
  double anguloY = 0,
  int? id = 1,
  double largura = 200,
}) => Rosto(
  esquerda: 100,
  topo: 100,
  direita: 100 + largura,
  base: 100 + largura,
  anguloX: 0,
  anguloY: anguloY,
  anguloZ: 0,
  probabilidadeSorriso: sorriso,
  probabilidadeOlhoEsquerdoAberto: olhoEsquerdo,
  probabilidadeOlhoDireitoAberto: olhoDireito,
  idDeRastreio: id,
);

FrameDeRostos frame(List<Rosto> rostos) =>
    FrameDeRostos(larguraImagem: 480, alturaImagem: 640, rostos: rostos);

/// Sequência de frames que cumpre o desafio, com o rosto de ID [id].
List<FrameDeRostos> framesQueCumprem(Desafio desafio, {int? id = 1}) {
  final sinalEsquerda = LimiaresProvaDeVida.sinalYParaEsquerda.toDouble();
  return switch (desafio) {
    Piscar() => [
      frame([rosto(id: id)]),
      frame([rosto(olhoEsquerdo: 0.05, olhoDireito: 0.05, id: id)]),
      frame([rosto(id: id)]),
    ],
    Sorrir() => [
      for (var i = 0; i < LimiaresProvaDeVida.framesComSorriso; i++)
        frame([rosto(sorriso: 0.95, id: id)]),
    ],
    VirarCabeca(lado: LadoCabeca.esquerda) => [
      frame([rosto(anguloY: 35 * sinalEsquerda, id: id)]),
    ],
    VirarCabeca(lado: LadoCabeca.direita) => [
      frame([rosto(anguloY: -35 * sinalEsquerda, id: id)]),
    ],
  };
}

void main() {
  late DateTime agora;
  late ProvaDeVida prova;

  /// Estes testes cuidam dos desafios. A estabilidade da qualidade fica em
  /// 1 frame, para 1 frame bom iniciar a prova como na Fase 2. Os testes da
  /// qualidade com os limites padrão ficam em `prova_de_vida_qualidade_test`.
  ProvaDeVida novaProva(int semente) => ProvaDeVida(
    random: Random(semente),
    relogio: () => agora,
    qualidade: AvaliadorDeQualidade(
      limites: const LimitesDeQualidade(framesParaAprovar: 1),
    ),
  );

  setUp(() {
    agora = DateTime(2026, 11, 29, 10);
    prova = novaProva(42);
  });

  /// Cumpre o desafio atual, qualquer que seja o sorteado.
  EstadoProvaDeVida cumprirDesafioAtual({int? id = 1}) {
    final atual = prova.estado as DesafioEmAndamento;
    late EstadoProvaDeVida estado;
    for (final f in framesQueCumprem(atual.desafio, id: id)) {
      estado = prova.processar(f);
    }
    return estado;
  }

  group('sorteio', () {
    test('sempre os 3 tipos de desafio, sem repetir', () {
      for (var semente = 0; semente < 50; semente++) {
        final desafios = ProvaDeVida.sortearDesafios(Random(semente));
        expect(desafios, hasLength(3));
        expect(desafios.whereType<Piscar>(), hasLength(1));
        expect(desafios.whereType<Sorrir>(), hasLength(1));
        expect(desafios.whereType<VirarCabeca>(), hasLength(1));
      }
    });

    test('a mesma semente dá a mesma ordem (teste determinístico)', () {
      String ordem(int semente) =>
          ProvaDeVida.sortearDesafios(Random(semente))
              .map((d) => d.instrucao)
              .join(' | ');

      expect(ordem(7), ordem(7));
    });

    test('sementes diferentes geram ordens e lados diferentes', () {
      final ordens = {
        for (var semente = 0; semente < 50; semente++)
          ProvaDeVida.sortearDesafios(Random(semente))
              .map((d) => d.instrucao)
              .join(' | '),
      };

      // 3! ordens × 2 lados = 12 combinações possíveis.
      expect(ordens.length, greaterThan(6));
    });
  });

  group('início', () {
    test('começa aguardando o rosto, sem prazo', () {
      expect(prova.estado, isA<AguardandoRosto>());

      agora = agora.add(const Duration(minutes: 5));
      expect(prova.verificarPrazo(), isA<AguardandoRosto>());
      expect(prova.processar(frame([])), isA<AguardandoRosto>());
    });

    test('com 2 rostos, continua aguardando e avisa', () {
      final estado = prova.processar(frame([rosto(id: 1), rosto(id: 2)]));

      expect(
        estado,
        isA<AguardandoRosto>().having(
          (e) => e.maisDeUmRosto,
          'maisDeUmRosto',
          isTrue,
        ),
      );
    });

    test('o primeiro rosto inicia o desafio 1 de 3 com o prazo', () {
      final estado = prova.processar(frame([rosto()]));

      expect(estado, isA<DesafioEmAndamento>());
      final emAndamento = estado as DesafioEmAndamento;
      expect(emAndamento.numero, 1);
      expect(emAndamento.total, 3);
      expect(emAndamento.concluidos, 0);
      expect(emAndamento.desafio, same(prova.desafios.first));
      expect(emAndamento.prazo, agora.add(prova.tempoPorDesafio));
      expect(emAndamento.tempoRestante, prova.tempoPorDesafio);
    });
  });

  group('aprovação', () {
    test('cumpre os 3 desafios na ordem sorteada', () {
      prova.processar(frame([rosto()]));

      expect(cumprirDesafioAtual(), isA<DesafioEmAndamento>());
      expect((prova.estado as DesafioEmAndamento).numero, 2);
      expect(cumprirDesafioAtual(), isA<DesafioEmAndamento>());
      expect((prova.estado as DesafioEmAndamento).numero, 3);

      final fim = cumprirDesafioAtual();
      expect(fim, isA<Aprovado>());
      expect((fim as Aprovado).desafios, prova.desafios);
    });

    test('aprova com várias sementes (todas as ordens)', () {
      for (var semente = 0; semente < 20; semente++) {
        prova = novaProva(semente);
        prova.processar(frame([rosto()]));
        cumprirDesafioAtual();
        cumprirDesafioAtual();

        expect(
          cumprirDesafioAtual(),
          isA<Aprovado>(),
          reason: 'semente $semente',
        );
      }
    });

    test('cada desafio ganha um prazo novo', () {
      prova.processar(frame([rosto()]));
      agora = agora.add(const Duration(seconds: 7));
      cumprirDesafioAtual();

      final segundo = prova.estado as DesafioEmAndamento;
      expect(segundo.numero, 2);
      expect(segundo.prazo, agora.add(prova.tempoPorDesafio));
    });

    test('frames sem rosto no meio pausam, sem reprovar', () {
      prova.processar(frame([rosto()]));

      expect(prova.processar(frame([])), isA<DesafioPausado>());
      // 1 frame bom retoma (a estabilidade aqui é de 1 frame).
      expect(prova.processar(frame([rosto()])), isA<DesafioEmAndamento>());
      expect(cumprirDesafioAtual(), isA<DesafioEmAndamento>());
    });

    test('estados finais ignoram os frames seguintes', () {
      prova.processar(frame([rosto()]));
      cumprirDesafioAtual();
      cumprirDesafioAtual();
      cumprirDesafioAtual();

      expect(prova.processar(frame([rosto(), rosto(id: 9)])), isA<Aprovado>());
      agora = agora.add(const Duration(minutes: 1));
      expect(prova.verificarPrazo(), isA<Aprovado>());
    });
  });

  group('timeout', () {
    test('o timer reprova quando o prazo vence, sem frame novo', () {
      prova.processar(frame([rosto()]));

      agora = agora.add(const Duration(seconds: 5));
      final antes = prova.verificarPrazo() as DesafioEmAndamento;
      expect(antes.tempoRestante, const Duration(seconds: 3));

      agora = agora.add(const Duration(seconds: 3));
      final estado = prova.verificarPrazo();
      expect(
        estado,
        isA<Reprovado>()
            .having((e) => e.motivo, 'motivo', MotivoReprovacao.tempoEsgotado)
            .having((e) => e.desafio, 'desafio', prova.desafios.first),
      );
    });

    test('o frame certo depois do prazo não aprova o desafio', () {
      prova.processar(frame([rosto()]));
      final frames = framesQueCumprem(prova.desafios.first);
      for (final f in frames.take(frames.length - 1)) {
        prova.processar(f);
      }
      agora = agora.add(const Duration(seconds: 9));

      // O último frame concluiria o desafio, mas o prazo é conferido antes.
      expect(
        prova.processar(frames.last),
        isA<Reprovado>().having(
          (e) => e.motivo,
          'motivo',
          MotivoReprovacao.tempoEsgotado,
        ),
      );
    });

    test('o timeout vale no último desafio também', () {
      prova.processar(frame([rosto()]));
      cumprirDesafioAtual();
      cumprirDesafioAtual();
      agora = agora.add(prova.tempoPorDesafio);

      expect(
        prova.verificarPrazo(),
        isA<Reprovado>().having(
          (e) => e.desafio,
          'desafio',
          prova.desafios.last,
        ),
      );
    });
  });

  group('segurança', () {
    test('reprova quando o ID do rosto muda no meio (outra pessoa)', () {
      prova.processar(frame([rosto(id: 1)]));
      cumprirDesafioAtual(id: 1);

      final estado = prova.processar(frame([rosto(id: 2)]));
      expect(
        estado,
        isA<Reprovado>().having(
          (e) => e.motivo,
          'motivo',
          MotivoReprovacao.rostoTrocado,
        ),
      );
    });

    test('o rosto trocado reprova mesmo no frame que cumpriria o desafio', () {
      prova.processar(frame([rosto(id: 1)]));
      cumprirDesafioAtual(id: 1);
      cumprirDesafioAtual(id: 1);

      final ultimos = framesQueCumprem(prova.desafios.last, id: 2);
      expect(
        prova.processar(ultimos.first),
        isA<Reprovado>().having(
          (e) => e.motivo,
          'motivo',
          MotivoReprovacao.rostoTrocado,
        ),
      );
    });

    test('reprova quando aparece um segundo rosto no meio', () {
      prova.processar(frame([rosto()]));

      final estado = prova.processar(
        frame([rosto(), rosto(id: 2, largura: 80)]),
      );
      expect(
        estado,
        isA<Reprovado>().having(
          (e) => e.motivo,
          'motivo',
          MotivoReprovacao.maisDeUmRosto,
        ),
      );
    });

    test('ID nulo não reprova (o ML Kit pode não rastrear)', () {
      prova.processar(frame([rosto(id: null)]));

      cumprirDesafioAtual(id: null);
      cumprirDesafioAtual(id: null);
      expect(cumprirDesafioAtual(id: null), isA<Aprovado>());
    });

    test('sem ID no início, o primeiro ID vira a referência', () {
      prova.processar(frame([rosto(id: null)]));

      expect(prova.processar(frame([rosto(id: 5)])), isA<DesafioEmAndamento>());
      expect(
        prova.processar(frame([rosto(id: 6)])),
        isA<Reprovado>().having(
          (e) => e.motivo,
          'motivo',
          MotivoReprovacao.rostoTrocado,
        ),
      );
    });
  });
}
