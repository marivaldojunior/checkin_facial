/// Estado da permissão de câmera.
enum PermissaoCamera { concedida, negada, negadaPermanentemente }

/// Consulta e pede a permissão de câmera.
///
/// O app depende desta interface, não do plugin. Assim os testes usam a
/// [FontePermissaoCameraFake] e rodam sem aparelho.
abstract interface class FontePermissaoCamera {
  Future<PermissaoCamera> status();

  Future<PermissaoCamera> solicitar();
}

/// Implementação em memória para testes.
final class FontePermissaoCameraFake implements FontePermissaoCamera {
  FontePermissaoCameraFake({
    this.atual = PermissaoCamera.negada,
    this.aposSolicitar = PermissaoCamera.concedida,
  });

  PermissaoCamera atual;

  /// Estado que o "usuário" escolhe quando o app pede a permissão.
  PermissaoCamera aposSolicitar;

  @override
  Future<PermissaoCamera> status() async => atual;

  @override
  Future<PermissaoCamera> solicitar() async => atual = aposSolicitar;
}
