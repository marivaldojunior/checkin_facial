import 'dart:convert';

import 'package:checkin_facial_core/checkin_facial_core.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Guarda o cadastro cifrado com o `flutter_secure_storage`.
///
/// No Android, o plugin cifra o valor com AES-GCM. A chave AES fica
/// embrulhada por uma chave RSA do **Android Keystore**, que não sai do
/// aparelho (no hardware seguro, quando o aparelho tem um). O valor cifrado
/// fica nas `SharedPreferences` do app.
///
/// O que fica gravado: só o JSON do `Cadastro.paraJson` (o vetor, o modelo,
/// as datas e a versão). Nunca a imagem.
///
/// Armadilhas do Keystore:
///
/// - **Backup.** O backup do Android pode copiar as `SharedPreferences` para
///   outro aparelho, mas não a chave do Keystore. Lá, o valor não abre. O
///   app desliga o backup no `AndroidManifest.xml` (`allowBackup="false"`):
///   o cadastro biométrico não deve sair do aparelho.
/// - **`resetOnError`** (padrão `true`): se a chave não abre o valor (uma
///   restauração de backup, ou um erro do Keystore em alguns aparelhos), o
///   plugin apaga os dados em vez de travar. Para este app é o certo: a
///   pessoa cadastra de novo.
/// - **Desinstalar** apaga a chave e os dados. Não existe "recuperar" o
///   cadastro, e isso é bom para a LGPD.
/// - **Sem biometria do sistema para ler** (`enforceBiometrics: false`): o
///   check-in já é a verificação da pessoa. Pedir a digital antes de ler o
///   vetor do rosto juntaria 2 biometrias no mesmo passo.
///
/// Fonte: a documentação de `AndroidOptions` do `flutter_secure_storage`
/// 11.x e https://developer.android.com/privacy-and-security/keystore
final class RepositorioDeCadastroSeguro implements RepositorioDeCadastro {
  RepositorioDeCadastroSeguro({FlutterSecureStorage? armazenamento})
    : _armazenamento = armazenamento ?? const FlutterSecureStorage();

  /// A versão do formato fica também dentro do JSON. A chave com `v1`
  /// permite gravar um formato novo sem apagar o antigo antes da migração.
  static const chave = 'checkin_facial.cadastro.v1';

  final FlutterSecureStorage _armazenamento;

  @override
  Future<Cadastro?> ler() async {
    final texto = await _armazenamento.read(key: chave);
    if (texto == null) return null;
    final Object? json;
    try {
      json = jsonDecode(texto);
    } on FormatException catch (erro) {
      throw CadastroIlegivel('$erro');
    }
    if (json is! Map<String, Object?>) {
      throw const CadastroIlegivel('o valor gravado não é um objeto JSON');
    }
    return Cadastro.deJson(json);
  }

  @override
  Future<void> salvar(Cadastro cadastro) =>
      _armazenamento.write(key: chave, value: jsonEncode(cadastro.paraJson()));

  @override
  Future<void> excluir() => _armazenamento.delete(key: chave);
}
