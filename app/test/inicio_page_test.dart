import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:checkin_facial_app/src/features/inicio/inicio_page.dart';
import 'package:checkin_facial_app/src/providers.dart';
import 'package:checkin_facial_core/checkin_facial_core.dart';

void main() {
  late RepositorioDeCadastroFake repositorio;

  setUp(() => repositorio = RepositorioDeCadastroFake());

  Future<void> abrir(
    WidgetTester tester,
    FontePermissaoCamera fonte, {
    bool modeloPresente = false,
  }) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          fontePermissaoCameraProvider.overrideWithValue(fonte),
          modeloPresenteProvider.overrideWith((ref) async => modeloPresente),
          repositorioDeCadastroProvider.overrideWithValue(repositorio),
        ],
        child: const MaterialApp(home: InicioPage()),
      ),
    );
    await tester.pump();
  }

  /// O botão com o [texto] (os botões com ícone criam subclasses privadas,
  /// por isso a busca é pelo tipo base).
  ButtonStyleButton botao(WidgetTester tester, String texto) =>
      tester.widget<ButtonStyleButton>(
        find.ancestor(
          of: find.text(texto),
          matching: find.byWidgetPredicate((w) => w is ButtonStyleButton),
        ),
      );

  /// A seção da Fase 4 fica no fim da lista, fora da tela de teste
  /// (800x600).
  Future<void> mostrar(WidgetTester tester, String texto) async {
    await tester.scrollUntilVisible(
      find.text(texto),
      100,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
  }

  Future<void> cadastrar() => repositorio.salvar(
    Cadastro(
      embedding: Embedding([1, 0, 0]),
      amostras: 3,
      idDoModelo: 'fake-v1',
      criadoEm: DateTime(2026, 11, 30, 10),
      consentimentoEm: DateTime(2026, 11, 30, 9, 59),
    ),
  );

  testWidgets('pede a permissão e mostra o novo estado', (tester) async {
    await abrir(tester, FontePermissaoCameraFake());
    expect(find.text('Negada'), findsOneWidget);
    expect(botao(tester, 'Fazer a prova de vida').onPressed, isNull);

    await tester.tap(find.text('Permitir'));
    await tester.pump();
    await tester.pump();

    expect(find.text('Concedida'), findsOneWidget);
    expect(find.text('Permitir'), findsNothing);
    expect(botao(tester, 'Fazer a prova de vida').onPressed, isNotNull);
  });

  testWidgets('permissão bloqueada não mostra o botão', (tester) async {
    await abrir(
      tester,
      FontePermissaoCameraFake(atual: PermissaoCamera.negadaPermanentemente),
    );

    expect(find.textContaining('Bloqueada'), findsOneWidget);
    expect(find.text('Permitir'), findsNothing);
  });

  group('reconhecimento (Fase 4)', () {
    final concedida = FontePermissaoCameraFake(
      atual: PermissaoCamera.concedida,
    );

    testWidgets('sem o modelo, o app avisa e desliga o cadastro', (
      tester,
    ) async {
      await abrir(tester, concedida);

      expect(
        find.text('Modelo ausente: veja assets/modelos/README.md'),
        findsOneWidget,
      );
      expect(find.text('Sem cadastro'), findsOneWidget);
      expect(botao(tester, 'Cadastrar rosto').onPressed, isNull);
      expect(botao(tester, 'Fazer check-in').onPressed, isNull);
      expect(botao(tester, 'Excluir cadastro').onPressed, isNull);
    });

    testWidgets('com o modelo e sem cadastro, só o cadastro fica ligado', (
      tester,
    ) async {
      await abrir(tester, concedida, modeloPresente: true);

      expect(find.text('Pronto'), findsOneWidget);
      expect(botao(tester, 'Cadastrar rosto').onPressed, isNotNull);
      expect(botao(tester, 'Fazer check-in').onPressed, isNull);
    });

    testWidgets('o cadastro abre o termo de consentimento', (tester) async {
      await abrir(tester, concedida, modeloPresente: true);

      await mostrar(tester, 'Cadastrar rosto');
      await tester.tap(find.text('Cadastrar rosto'));
      await tester.pumpAndSettle();

      expect(find.text('Termo de consentimento'), findsOneWidget);
    });

    testWidgets('com cadastro, liga o check-in e permite excluir', (
      tester,
    ) async {
      await cadastrar();
      await abrir(tester, concedida, modeloPresente: true);

      expect(
        find.text('Cadastrado em 30/11/2026 (3 amostras)'),
        findsOneWidget,
      );
      expect(find.text('Cadastrar de novo'), findsOneWidget);
      expect(botao(tester, 'Fazer check-in').onPressed, isNotNull);

      await mostrar(tester, 'Excluir cadastro');
      await tester.tap(find.text('Excluir cadastro'));
      await tester.pumpAndSettle();
      expect(find.text('Excluir o cadastro?'), findsOneWidget);

      // Cancelar não apaga nada.
      await tester.tap(find.text('Cancelar'));
      await tester.pumpAndSettle();
      expect(await repositorio.ler(), isNotNull);

      await tester.tap(find.text('Excluir cadastro'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Excluir'));
      await tester.pumpAndSettle();

      expect(await repositorio.ler(), isNull);
      expect(find.text('Sem cadastro'), findsOneWidget);
      expect(find.text('Cadastro excluído.'), findsOneWidget);
    });
  });
}
