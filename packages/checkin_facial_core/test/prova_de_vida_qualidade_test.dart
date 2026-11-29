import 'dart:math';

import 'package:checkin_facial_core/checkin_facial_core.dart';
import 'package:test/test.dart';

/// Rosto bom com os limites padrão da qualidade.
Rosto rosto({
  double tamanho = 200,
  double anguloY = 0,
  double olhos = 0.95,
  double sorriso = 0.05,
  int id = 1,
}) => Rosto(
  esquerda: 140,
  topo: 200,
  direita: 140 + tamanho,
  base: 200 + tamanho,
  anguloX: 0,
  anguloY: anguloY,
  anguloZ: 0,
  probabilidadeSorriso: sorriso,
  probabilidadeOlhoEsquerdoAberto: olhos,
  probabilidadeOlhoDireitoAberto: olhos,
  idDeRastreio: id,
);

FrameDeRostos frame(List<Rosto> rostos, {double luz = 120}) => FrameDeRostos(
  larguraImagem: 480,
  alturaImagem: 640,
  rostos: rostos,
  luminanciaMedia: luz,
);

final bom = frame([rosto()]);
final escuro = frame([rosto()], luz: 20);
final pequeno = frame([rosto(tamanho: 100)]);

void main() {
  const padrao = LimitesDeQualidade();
  late DateTime agora;
  late ProvaDeVida prova;

  setUp(() {
    agora = DateTime(2026, 11, 29, 10);
    prova = ProvaDeVida(random: Random(42), relogio: () => agora);
  });

  /// Manda [quantos] frames iguais e devolve o último estado.
  EstadoProvaDeVida repetir(FrameDeRostos f, int quantos) {
    late EstadoProvaDeVida estado;
    for (var i = 0; i < quantos; i++) {
      estado = prova.processar(f);
    }
    return estado;
  }

  void comecar() => repetir(bom, padrao.framesParaAprovar);

  /// Procura a primeira semente em que o primeiro desafio passa no [teste].
  ProvaDeVida provaQueComecaCom(bool Function(Desafio) teste) {
    for (var semente = 0; ; semente++) {
      final p = ProvaDeVida(random: Random(semente), relogio: () => agora);
      if (teste(p.desafios.first)) return p;
    }
  }

  group('início', () {
    test('não começa antes de N frames bons seguidos', () {
      final antes = repetir(bom, padrao.framesParaAprovar - 1);
      expect(antes, isA<AguardandoRosto>());

      expect(prova.processar(bom), isA<DesafioEmAndamento>());
    });

    test('com qualidade ruim, aguarda e diz o motivo', () {
      expect(
        prova.processar(escuro),
        isA<AguardandoRosto>().having(
          (e) => e.qualidade.principal,
          'motivo',
          MotivoRecusa.poucaLuz,
        ),
      );
      expect(
        prova.processar(pequeno),
        isA<AguardandoRosto>().having(
          (e) => e.qualidade.principal,
          'motivo',
          MotivoRecusa.rostoPequeno,
        ),
      );
    });

    test('o tempo não corre antes do início, mesmo com qualidade ruim', () {
      prova.processar(escuro);
      agora = agora.add(const Duration(minutes: 5));

      expect(prova.verificarPrazo(), isA<AguardandoRosto>());
    });
  });

  group('perda de qualidade durante o desafio', () {
    test('pausa e congela o tempo restante', () {
      comecar();
      agora = agora.add(const Duration(seconds: 3));

      final pausado = prova.processar(escuro);
      expect(
        pausado,
        isA<DesafioPausado>()
            .having((e) => e.numero, 'numero', 1)
            .having((e) => e.tempoRestante, 'tempoRestante', seconds(5))
            .having(
              (e) => e.qualidade.principal,
              'motivo',
              MotivoRecusa.poucaLuz,
            ),
      );

      // O tempo do desafio não diminui durante a pausa.
      agora = agora.add(const Duration(seconds: 4));
      expect(
        prova.verificarPrazo(),
        isA<DesafioPausado>()
            .having((e) => e.tempoRestante, 'tempoRestante', seconds(5))
            .having((e) => e.pausaRestante, 'pausaRestante', seconds(6)),
      );
    });

    test('volta com o tempo que restava, depois de N frames bons', () {
      comecar();
      agora = agora.add(const Duration(seconds: 3));
      prova.processar(escuro);
      agora = agora.add(const Duration(seconds: 4));

      expect(repetir(bom, padrao.framesParaAprovar - 1), isA<DesafioPausado>());
      final volta = prova.processar(bom);
      expect(
        volta,
        isA<DesafioEmAndamento>()
            .having((e) => e.tempoRestante, 'tempoRestante', seconds(5))
            .having((e) => e.prazo, 'prazo', agora.add(seconds(5))),
      );
    });

    test('o prazo não vence durante a pausa', () {
      comecar();
      prova.processar(escuro);
      agora = agora.add(const Duration(seconds: 9));

      // 9 s passaram do prazo de 8 s, mas o desafio estava pausado.
      expect(prova.verificarPrazo(), isA<DesafioPausado>());
    });

    test('a pausa longa demais reprova (limite da prova inteira)', () {
      comecar();
      prova.processar(escuro);
      agora = agora.add(const Duration(seconds: 6));
      repetir(bom, padrao.framesParaAprovar);
      expect(prova.estado, isA<DesafioEmAndamento>());

      // A segunda pausa soma com a primeira: 6 s + 4 s = 10 s.
      prova.processar(escuro);
      agora = agora.add(const Duration(seconds: 4));
      expect(
        prova.verificarPrazo(),
        isA<Reprovado>().having(
          (e) => e.motivo,
          'motivo',
          MotivoReprovacao.qualidadeInsuficiente,
        ),
      );
    });

    test('a pausa descarta o progresso parcial do desafio', () {
      // A piscada é o desafio com fases: o progresso parcial fica visível.
      prova = provaQueComecaCom((d) => d is Piscar);
      comecar();

      prova.processar(frame([rosto()])); // olhos abertos
      prova.processar(frame([rosto(olhos: 0.05)])); // olhos fechados
      prova.processar(escuro); // pausa no meio da piscada
      repetir(bom, padrao.framesParaAprovar); // volta

      // Só reabrir os olhos não conclui: a piscada começa do zero.
      expect(prova.processar(bom), isA<DesafioEmAndamento>());
      expect(
        (prova.estado as DesafioEmAndamento).numero,
        1,
        reason: 'a piscada antiga não conta',
      );
      prova.processar(frame([rosto(olhos: 0.05)]));
      prova.processar(bom);
      expect((prova.estado as DesafioEmAndamento).numero, 2);
    });

    test('o frame ruim não chega ao detector do desafio', () {
      prova = provaQueComecaCom((d) => d is Sorrir);
      comecar();

      // Sorrisos com pouca luz: a qualidade pausa e o desafio não conclui.
      final sorrisoEscuro = frame([rosto(sorriso: 0.95)], luz: 20);
      expect(
        repetir(sorrisoEscuro, LimiaresProvaDeVida.framesComSorriso + 2),
        isA<DesafioPausado>(),
      );
    });

    test('virar o rosto pausa os desafios que não pedem a virada', () {
      prova = provaQueComecaCom((d) => d is! VirarCabeca);
      comecar();

      expect(
        prova.processar(frame([rosto(anguloY: 30)])),
        isA<DesafioPausado>().having(
          (e) => e.qualidade.principal,
          'motivo',
          MotivoRecusa.rostoVirado,
        ),
      );
    });

    test('no desafio "vire a cabeça", o ângulo Y não pausa', () {
      prova = provaQueComecaCom((d) => d is VirarCabeca);
      comecar();
      final lado = (prova.desafios.first as VirarCabeca).lado;
      final sinal =
          LimiaresProvaDeVida.sinalYParaEsquerda *
          (lado == LadoCabeca.esquerda ? 1 : -1);

      final estado = prova.processar(frame([rosto(anguloY: 35.0 * sinal)]));
      expect(estado, isA<DesafioEmAndamento>());
      expect((estado as DesafioEmAndamento).numero, 2);
    });
  });

  group('segurança na pausa', () {
    test('mais de 1 rosto reprova, mesmo na pausa', () {
      comecar();
      prova.processar(escuro);

      expect(
        prova.processar(frame([rosto(), rosto(tamanho: 60, id: 2)])),
        isA<Reprovado>().having(
          (e) => e.motivo,
          'motivo',
          MotivoReprovacao.maisDeUmRosto,
        ),
      );
    });

    test('o rosto trocado reprova, mesmo na pausa', () {
      comecar();
      prova.processar(frame([]));

      expect(
        prova.processar(frame([rosto(id: 9)], luz: 20)),
        isA<Reprovado>().having(
          (e) => e.motivo,
          'motivo',
          MotivoReprovacao.rostoTrocado,
        ),
      );
    });
  });
}

Duration seconds(int s) => Duration(seconds: s);
