import 'plataforma_api.g.dart';

/// Fachada sobre o código gerado pelo Pigeon. O app usa esta classe por meio
/// de um adaptador das interfaces do pacote `_core`.
class PlataformaNativa {
  PlataformaNativa({PlataformaHostApi? api})
    : _api = api ?? PlataformaHostApi();

  final PlataformaHostApi _api;

  Future<StatusPermissaoMsg> statusPermissaoCamera() =>
      _api.statusPermissaoCamera();

  Future<StatusPermissaoMsg> solicitarPermissaoCamera() =>
      _api.solicitarPermissaoCamera();
}
