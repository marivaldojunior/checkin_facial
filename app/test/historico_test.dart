import 'dart:io';

import 'package:checkin_facial_app/src/ambiente.dart';
import 'package:checkin_facial_app/src/features/historico/historico_page.dart';
import 'package:checkin_facial_app/src/infra/repositorio_de_historico_em_arquivo.dart';
import 'package:checkin_facial_app/src/providers.dart';
import 'package:checkin_facial_core/checkin_facial_core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  final agora = DateTime.utc(2026, 11, 30, 12);

  RegistroDeCheckin registro(
    int minutosAtras, [
    ResultadoDoCheckin resultado = ResultadoDoCheckin.aprovado,
  ]) => RegistroDeCheckin(
    dataHora: agora.subtract(Duration(minutes: minutosAtras)),
    resultado: resultado,
  );

  group('RepositorioDeHistoricoEmArquivo', () {
    late Directory pasta;
    late RepositorioDeHistoricoEmArquivo repo;

    setUp(() async {
      pasta = await Directory.systemTemp.createTemp('historico_');
      repo = RepositorioDeHistoricoEmArquivo(
        pasta: () async => pasta,
        relogio: () => agora,
      );
    });

    tearDown(() => pasta.delete(recursive: true));

    File arquivo() => File(
      '${pasta.path}${Platform.pathSeparator}'
      '${RepositorioDeHistoricoEmArquivo.nomeDoArquivo}',
    );

    test('sem arquivo, a lista começa vazia', () async {
      expect(await repo.listar(), isEmpty);
    });

    test('grava, lê e não deixa o arquivo temporário', () async {
      await repo.adicionar(registro(2));
      await repo.adicionar(registro(1));

      expect(await repo.listar(), [registro(1), registro(2)]);
      expect(pasta.listSync().map((e) => e.uri.pathSegments.last), [
        RepositorioDeHistoricoEmArquivo.nomeDoArquivo,
      ]);
    });

    test('20 check-ins juntos não perdem nenhum registro', () async {
      // Sem a fila de operações, as leituras paralelas veriam o mesmo
      // arquivo, e cada escrita apagaria a anterior.
      await Future.wait([
        for (var i = 0; i < 20; i++) repo.adicionar(registro(i)),
      ]);
      expect(await repo.listar(), hasLength(20));
    });

    test('a política de retenção vale ao gravar', () async {
      final curto = RepositorioDeHistoricoEmArquivo(
        pasta: () async => pasta,
        relogio: () => agora,
        politica: const PoliticaDeRetencao(maximo: 2),
      );
      for (var i = 3; i >= 1; i--) {
        await curto.adicionar(registro(i));
      }
      expect(await curto.listar(), [registro(1), registro(2)]);
    });

    test('um arquivo corrompido não trava: o histórico recomeça', () async {
      await arquivo().writeAsString('{"formato":1,"regis');
      expect(await repo.listar(), isEmpty);
      await repo.adicionar(registro(1));
      expect(await repo.listar(), [registro(1)]);
    });

    test('um arquivo de versão nova não é regravado', () async {
      const texto = '{"formato":2,"registros":[]}';
      await arquivo().writeAsString(texto);

      await expectLater(repo.listar(), throwsA(isA<HistoricoDeVersaoNova>()));
      await expectLater(
        repo.adicionar(registro(1)),
        throwsA(isA<HistoricoDeVersaoNova>()),
      );
      expect(await arquivo().readAsString(), texto);
    });

    test('apagarTudo remove o arquivo', () async {
      await repo.adicionar(registro(1));
      await repo.apagarTudo();
      expect(arquivo().existsSync(), isFalse);
      expect(await repo.listar(), isEmpty);
    });
  });

  group('HistoricoPage', () {
    late RepositorioDeHistoricoFake historico;

    Future<void> abrir(
      WidgetTester tester, {
      Ambiente ambiente = Ambiente.dev,
    }) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            ambienteProvider.overrideWithValue(ambiente),
            repositorioDeHistoricoProvider.overrideWithValue(historico),
          ],
          child: const MaterialApp(home: HistoricoPage()),
        ),
      );
      await tester.pumpAndSettle();
    }

    setUp(() => historico = RepositorioDeHistoricoFake(relogio: () => agora));

    testWidgets('sem registros, explica o que aparece aqui', (tester) async {
      await abrir(tester);
      expect(find.textContaining('Nenhum check-in ainda'), findsOneWidget);
    });

    testWidgets('mostra o resumo, o resultado e o motivo', (tester) async {
      await historico.adicionar(
        RegistroDeCheckin(
          dataHora: agora,
          resultado: ResultadoDoCheckin.aprovado,
          similaridade: 0.8123,
        ),
      );
      await historico.adicionar(
        RegistroDeCheckin(
          dataHora: agora.subtract(const Duration(minutes: 5)),
          resultado: ResultadoDoCheckin.reprovado,
          motivo: MotivoDaFalha.provaDeVidaReprovada.name,
          detalhe: MotivoReprovacao.tempoEsgotado.name,
        ),
      );
      await abrir(tester);

      expect(
        find.text('2 tentativas · 1 aprovadas · 1 não aprovadas'),
        findsOneWidget,
      );
      expect(find.text('Check-in aprovado'), findsOneWidget);
      expect(find.text('Check-in reprovado'), findsOneWidget);
      expect(
        find.textContaining(MotivoReprovacao.tempoEsgotado.descricao),
        findsOneWidget,
      );
      expect(find.textContaining('Similaridade: 0.812'), findsOneWidget);
    });

    testWidgets('o prod não mostra a similaridade', (tester) async {
      await historico.adicionar(
        RegistroDeCheckin(
          dataHora: agora,
          resultado: ResultadoDoCheckin.aprovado,
          similaridade: 0.8,
        ),
      );
      await abrir(tester, ambiente: Ambiente.prod);
      expect(find.textContaining('Similaridade'), findsNothing);
    });

    testWidgets('apagar pede confirmação e limpa a lista', (tester) async {
      await historico.adicionar(registro(1));
      await abrir(tester);

      await tester.tap(find.byTooltip('Apagar o histórico'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cancelar'));
      await tester.pumpAndSettle();
      expect(await historico.listar(), hasLength(1));

      await tester.tap(find.byTooltip('Apagar o histórico'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Apagar'));
      await tester.pumpAndSettle();
      expect(await historico.listar(), isEmpty);
      expect(find.textContaining('Nenhum check-in ainda'), findsOneWidget);
    });
  });
}
