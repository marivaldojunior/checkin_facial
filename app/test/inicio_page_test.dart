import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:checkin_facial_app/src/features/inicio/inicio_page.dart';
import 'package:checkin_facial_app/src/providers.dart';
import 'package:checkin_facial_core/checkin_facial_core.dart';

void main() {
  Future<void> abrir(WidgetTester tester, FontePermissaoCamera fonte) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [fontePermissaoCameraProvider.overrideWithValue(fonte)],
        child: const MaterialApp(home: InicioPage()),
      ),
    );
    await tester.pump();
  }

  /// O botão só fica ativo com a permissão de câmera concedida.
  ButtonStyleButton botaoProvaDeVida(WidgetTester tester) =>
      tester.widget<ButtonStyleButton>(
        find.ancestor(
          of: find.text('Fazer a prova de vida'),
          matching: find.byWidgetPredicate((w) => w is ButtonStyleButton),
        ),
      );

  testWidgets('pede a permissão e mostra o novo estado', (tester) async {
    await abrir(tester, FontePermissaoCameraFake());
    expect(find.text('Negada'), findsOneWidget);
    expect(botaoProvaDeVida(tester).onPressed, isNull);

    await tester.tap(find.text('Permitir'));
    await tester.pump();
    await tester.pump();

    expect(find.text('Concedida'), findsOneWidget);
    expect(find.text('Permitir'), findsNothing);
    expect(botaoProvaDeVida(tester).onPressed, isNotNull);
  });

  testWidgets('permissão bloqueada não mostra o botão', (tester) async {
    await abrir(
      tester,
      FontePermissaoCameraFake(atual: PermissaoCamera.negadaPermanentemente),
    );

    expect(find.textContaining('Bloqueada'), findsOneWidget);
    expect(find.text('Permitir'), findsNothing);
  });
}
