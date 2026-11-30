import 'package:checkin_facial_core/checkin_facial_core.dart';
import 'package:checkin_facial_native/checkin_facial_native.dart';

/// Adaptador entre o plugin e a interface `ControleDaCamera` do `_core`.
final class ControleDaCameraNativo implements ControleDaCamera {
  ControleDaCameraNativo({PlataformaNativa? plataforma})
    : _plataforma = plataforma ?? PlataformaNativa();

  final PlataformaNativa _plataforma;

  @override
  Future<void> usarLente(LenteDaCamera lente) =>
      _plataforma.usarLenteFrontal(lente == LenteDaCamera.frontal);

  @override
  Future<void> usarModoDeEscala(ModoDeEscala modo) =>
      _plataforma.usarModoDeEscala(switch (modo) {
        ModoDeEscala.preencherCentro => ModoDeEscalaMsg.preencherCentro,
        ModoDeEscala.ajustarCentro => ModoDeEscalaMsg.ajustarCentro,
      });
}
