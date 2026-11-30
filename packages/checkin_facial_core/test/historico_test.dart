import 'package:checkin_facial_core/checkin_facial_core.dart';
import 'package:test/test.dart';

void main() {
  final agora = DateTime.utc(2026, 11, 30, 12);

  group('registroDoCheckin', () {
    test('mesma pessoa vira "aprovado", sem a similaridade por padrão', () {
      final r = registroDoCheckin(
        const FluxoComparado(MesmaPessoa(similaridade: 0.8, limiar: 0.5)),
        agora: agora,
      );
      expect(r?.resultado, ResultadoDoCheckin.aprovado);
      expect(r?.similaridade, isNull);
    });

    test('a similaridade só entra quando o app pede (flavor dev)', () {
      final r = registroDoCheckin(
        const FluxoComparado(OutraPessoa(similaridade: 0.31, limiar: 0.5)),
        agora: agora,
        guardarSimilaridade: true,
      );
      expect(r?.resultado, ResultadoDoCheckin.rostoDiferente);
      expect(r?.similaridade, 0.31);
    });

    test('a prova de vida reprovada guarda o motivo e o detalhe', () {
      final r = registroDoCheckin(
        const FluxoFalhou(
          MotivoDaFalha.provaDeVidaReprovada,
          reprovacao: MotivoReprovacao.tempoEsgotado,
        ),
        agora: agora,
      )!;
      expect(r.resultado, ResultadoDoCheckin.reprovado);
      expect(r.motivo, 'provaDeVidaReprovada');
      expect(r.detalhe, 'tempoEsgotado');
      // O detalhe é mais específico que o motivo.
      expect(r.descricao, MotivoReprovacao.tempoEsgotado.descricao);
    });

    test('a comparação indisponível guarda o motivo', () {
      final r = registroDoCheckin(
        const FluxoComparado(
          ComparacaoIndisponivel(MotivoDaIndisponibilidade.modeloAusente),
        ),
        agora: agora,
      )!;
      expect(r.resultado, ResultadoDoCheckin.indisponivel);
      expect(r.descricao, MotivoDaIndisponibilidade.modeloAusente.mensagem);
    });

    test('os estados do meio do fluxo não viram registro', () {
      expect(
        registroDoCheckin(
          const FluxoCapturando(amostra: 1, total: 1),
          agora: agora,
        ),
        isNull,
      );
    });

    test('a data fica em UTC', () {
      final local = DateTime(2026, 11, 30, 9);
      final r = registroDoCheckin(
        const FluxoFalhou(MotivoDaFalha.tempoEsgotado),
        agora: local,
      )!;
      expect(r.dataHora.isUtc, isTrue);
      expect(r.dataHora, local.toUtc());
    });
  });

  group('PoliticaDeRetencao', () {
    RegistroDeCheckin registro(int diasAtras) => RegistroDeCheckin(
      dataHora: agora.subtract(Duration(days: diasAtras)),
      resultado: ResultadoDoCheckin.aprovado,
    );

    test('tira os registros mais velhos que o prazo', () {
      final ficam = const PoliticaDeRetencao(dias: 30)
          .aplicar([registro(31), registro(30), registro(1)], agora: agora);
      expect(ficam, [registro(1), registro(30)]);
    });

    test('guarda no máximo N registros, os mais recentes', () {
      final ficam = const PoliticaDeRetencao(maximo: 2)
          .aplicar([registro(3), registro(1), registro(2)], agora: agora);
      expect(ficam, [registro(1), registro(2)]);
    });
  });

  test('o resumo conta os aprovados e os não aprovados', () {
    final resumo = ResumoDoHistorico.de([
      RegistroDeCheckin(
        dataHora: agora,
        resultado: ResultadoDoCheckin.aprovado,
      ),
      RegistroDeCheckin(
        dataHora: agora,
        resultado: ResultadoDoCheckin.reprovado,
      ),
      RegistroDeCheckin(
        dataHora: agora,
        resultado: ResultadoDoCheckin.rostoDiferente,
      ),
    ]);
    expect((resumo.total, resumo.aprovados, resumo.naoAprovados), (3, 1, 2));
  });

  group('formato JSON', () {
    test('ida e volta sem perda', () {
      final registros = [
        RegistroDeCheckin(
          dataHora: agora,
          resultado: ResultadoDoCheckin.reprovado,
          motivo: 'provaDeVidaReprovada',
          detalhe: 'rostoTrocado',
        ),
        RegistroDeCheckin(
          dataHora: agora.subtract(const Duration(hours: 1)),
          resultado: ResultadoDoCheckin.aprovado,
          similaridade: 0.72,
        ),
      ];
      expect(decodificarHistorico(codificarHistorico(registros)), registros);
    });

    test('os campos nulos ficam fora do JSON', () {
      final texto = codificarHistorico([
        RegistroDeCheckin(
          dataHora: agora,
          resultado: ResultadoDoCheckin.aprovado,
        ),
      ]);
      expect(texto, isNot(contains('motivo')));
      expect(texto, isNot(contains('similaridade')));
    });

    test('um registro inválido sai, e os outros ficam', () {
      const texto =
          '{"formato":1,"registros":['
          '{"dataHora":"2026-11-30T12:00:00.000Z","resultado":"aprovado"},'
          '{"dataHora":"2026-11-30T12:00:00.000Z","resultado":"novo"},'
          '{"resultado":"aprovado"},'
          '42]}';
      expect(decodificarHistorico(texto), hasLength(1));
    });

    test('uma versão mais nova lança, para o app não regravar o arquivo', () {
      expect(
        () => decodificarHistorico('{"formato":2,"registros":[]}'),
        throwsA(isA<HistoricoDeVersaoNova>()),
      );
    });

    test('um texto sem formato ou sem a lista lança FormatException', () {
      expect(() => decodificarHistorico('[]'), throwsFormatException);
      expect(
        () => decodificarHistorico('{"formato":1}'),
        throwsFormatException,
      );
    });

    test('um motivo desconhecido não quebra a descrição', () {
      final r = RegistroDeCheckin(
        dataHora: agora,
        resultado: ResultadoDoCheckin.reprovado,
        motivo: 'motivoDeUmaVersaoNova',
      );
      expect(r.descricao, isNull);
    });
  });

  test('o repositório fake aplica a política ao adicionar', () async {
    final repo = RepositorioDeHistoricoFake(
      politica: const PoliticaDeRetencao(maximo: 2),
      relogio: () => agora,
    );
    for (var i = 3; i >= 1; i--) {
      await repo.adicionar(
        RegistroDeCheckin(
          dataHora: agora.subtract(Duration(minutes: i)),
          resultado: ResultadoDoCheckin.aprovado,
        ),
      );
    }
    final lista = await repo.listar();
    expect(lista.map((r) => r.dataHora), [
      agora.subtract(const Duration(minutes: 1)),
      agora.subtract(const Duration(minutes: 2)),
    ]);
    await repo.apagarTudo();
    expect(await repo.listar(), isEmpty);
  });
}
