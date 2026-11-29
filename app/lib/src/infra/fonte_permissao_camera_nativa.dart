import 'package:checkin_facial_core/checkin_facial_core.dart';
import 'package:checkin_facial_native/checkin_facial_native.dart';

/// Adaptador entre o plugin nativo e a interface do `_core`. É o único lugar
/// do app que conhece os tipos gerados pelo Pigeon (`...Msg`).
final class FontePermissaoCameraNativa implements FontePermissaoCamera {
  FontePermissaoCameraNativa({PlataformaNativa? plataforma})
    : _plataforma = plataforma ?? PlataformaNativa();

  final PlataformaNativa _plataforma;

  @override
  Future<PermissaoCamera> status() async =>
      _converter(await _plataforma.statusPermissaoCamera());

  @override
  Future<PermissaoCamera> solicitar() async =>
      _converter(await _plataforma.solicitarPermissaoCamera());

  static PermissaoCamera _converter(StatusPermissaoMsg msg) => switch (msg) {
    StatusPermissaoMsg.concedida => PermissaoCamera.concedida,
    StatusPermissaoMsg.negada => PermissaoCamera.negada,
    StatusPermissaoMsg.negadaPermanentemente =>
      PermissaoCamera.negadaPermanentemente,
  };
}
