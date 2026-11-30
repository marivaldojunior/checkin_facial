import 'plataforma_api.g.dart' as pigeon;
import 'plataforma_api.g.dart'
    show
        CapturaDeRostoMsg,
        FrameDeRostosMsg,
        ModoDeEscalaMsg,
        PedidoDeRecorteMsg,
        PlataformaHostApi,
        StatusPermissaoMsg;

/// Fachada sobre o código gerado pelo Pigeon. O app usa esta classe por meio
/// de adaptadores das interfaces do pacote `_core`.
class PlataformaNativa {
  PlataformaNativa({PlataformaHostApi? api})
    : _api = api ?? PlataformaHostApi();

  final PlataformaHostApi _api;

  /// Um único EventChannel para o app todo, compartilhado entre os ouvintes.
  static final Stream<FrameDeRostosMsg> _frames = pigeon
      .frames()
      .asBroadcastStream();

  /// Resultado da detecção de cada frame. Só recebe dados enquanto o widget
  /// `CameraPreviewNativa` está na tela e a análise não está pausada.
  Stream<FrameDeRostosMsg> get frames => _frames;

  Future<StatusPermissaoMsg> statusPermissaoCamera() =>
      _api.statusPermissaoCamera();

  Future<StatusPermissaoMsg> solicitarPermissaoCamera() =>
      _api.solicitarPermissaoCamera();

  Future<void> pausarAnalise() => _api.pausarAnalise();

  Future<void> retomarAnalise() => _api.retomarAnalise();

  Future<void> usarLenteFrontal(bool frontal) => _api.usarLenteFrontal(frontal);

  Future<void> usarModoDeEscala(ModoDeEscalaMsg modo) =>
      _api.usarModoDeEscala(modo);

  /// Recorta e alinha o rosto do próximo frame analisado (Fase 4). Lança um
  /// `PlatformException` com a análise pausada ou com outro pedido no meio.
  Future<CapturaDeRostoMsg> capturarRosto(PedidoDeRecorteMsg pedido) =>
      _api.capturarRosto(pedido);
}
