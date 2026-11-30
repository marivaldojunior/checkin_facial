import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../providers.dart';
import 'fluxo_biometrico_controller.dart';
import 'fluxo_biometrico_page.dart';

/// Termo de consentimento, antes do cadastro.
///
/// O dado biométrico é dado pessoal **sensível** (LGPD, art. 5º, II). Sem
/// outra base legal, o tratamento pede o consentimento "de forma específica
/// e destacada, para finalidades específicas" (art. 11, I). Por isso o termo
/// é uma tela própria, antes da câmera, com uma caixa que a pessoa marca.
/// Ele não fica escondido num texto geral de uso.
///
/// O texto diz o que é guardado, onde, para quê, por quanto tempo e como
/// excluir (art. 9º: o direito à informação clara).
///
/// A data do aceite vai com o cadastro (`Cadastro.consentimentoEm`): o
/// controlador precisa provar o consentimento (art. 8º, § 2º).
///
/// Fonte: Lei 13.709/2018, http://www.planalto.gov.br/ccivil_03/_ato2015-2018/2018/lei/l13709.htm
class ConsentimentoPage extends ConsumerStatefulWidget {
  const ConsentimentoPage({super.key});

  @override
  ConsumerState<ConsentimentoPage> createState() => _ConsentimentoPageState();
}

class _ConsentimentoPageState extends ConsumerState<ConsentimentoPage> {
  var _concordo = false;

  static const _itens = [
    (
      'O que o app guarda',
      'Um vetor de números (o "embedding") calculado a partir do seu rosto. '
          'O app não guarda foto nem vídeo. A imagem do rosto existe só na '
          'memória, durante a captura.',
    ),
    (
      'Para quê',
      'Confirmar que é você no check-in deste aparelho. O app compara o seu '
          'rosto só com o seu cadastro (comparação 1:1).',
    ),
    (
      'Onde fica',
      'Só neste aparelho, cifrado com uma chave do Android Keystore. O vetor '
          'não vai para a internet nem para o backup do Android.',
    ),
    ('Por quanto tempo', 'Até você excluir o cadastro ou desinstalar o app.'),
    (
      'Seus direitos',
      'Você pode excluir o cadastro a qualquer momento, na tela inicial. A '
          'exclusão apaga o vetor e a data deste consentimento.',
    ),
    (
      'Limite',
      'A prova de vida deste app é simples. Ela não resiste a um vídeo do seu '
          'rosto. Este é um app de estudo: não use para controle de acesso '
          'real.',
    ),
  ];

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('Termo de consentimento')),
      // O texto rola, e a caixa e os botões ficam fixos embaixo: a pessoa vê
      // sempre o que precisa marcar, mesmo numa tela pequena.
      body: Column(
        children: [
          Expanded(
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                Text(
                  'Biometria facial é um dado pessoal sensível (LGPD, art. '
                  '5º, II). O cadastro só acontece com o seu consentimento '
                  '(art. 11, I).',
                  style: tema.textTheme.titleMedium,
                ),
                const SizedBox(height: 16),
                for (final (titulo, texto) in _itens) ...[
                  Text(titulo, style: tema.textTheme.titleSmall),
                  const SizedBox(height: 4),
                  Text(texto),
                  const SizedBox(height: 12),
                ],
              ],
            ),
          ),
          const Divider(height: 1),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  CheckboxListTile(
                    value: _concordo,
                    onChanged: (valor) =>
                        setState(() => _concordo = valor ?? false),
                    controlAffinity: ListTileControlAffinity.leading,
                    contentPadding: EdgeInsets.zero,
                    title: const Text(
                      'Li e concordo com o uso do meu rosto para esta '
                      'finalidade.',
                    ),
                  ),
                  FilledButton(
                    onPressed: _concordo ? _continuar : null,
                    child: const Text('Concordo e continuar'),
                  ),
                  TextButton(
                    onPressed: () => Navigator.of(context).pop(),
                    child: const Text('Não concordo'),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// Troca o termo pelo cadastro (`pushReplacement`): o botão "voltar" do
  /// cadastro leva à tela inicial, e não de volta ao termo já aceito.
  void _continuar() {
    final agora = ref.read(relogioProvider)();
    Navigator.of(context).pushReplacement(
      MaterialPageRoute<void>(
        builder: (_) =>
            FluxoBiometricoPage(pedido: PedidoDoFluxo.cadastro(agora)),
      ),
    );
  }
}
