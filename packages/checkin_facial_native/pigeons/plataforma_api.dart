// Contrato da ponte Flutter <-> Kotlin. O Pigeon lê este arquivo e gera o
// código Dart e Kotlin. Para gerar de novo, rode na raiz do monorepo:
//   dart run melos run pigeon
import 'package:pigeon/pigeon.dart';

@ConfigurePigeon(
  PigeonOptions(
    dartOut: 'lib/src/plataforma_api.g.dart',
    dartPackageName: 'checkin_facial_native',
    kotlinOut:
        'android/src/main/kotlin/com/checkinfacial/checkin_facial_native/PlataformaApi.g.kt',
    kotlinOptions: KotlinOptions(
      package: 'com.checkinfacial.checkin_facial_native',
    ),
  ),
)
/// Estado da permissão de câmera.
enum StatusPermissaoMsg { concedida, negada, negadaPermanentemente }

/// Métodos que o Dart chama no Kotlin. Cada fase adiciona métodos aqui.
@HostApi()
abstract class PlataformaHostApi {
  StatusPermissaoMsg statusPermissaoCamera();

  @async
  StatusPermissaoMsg solicitarPermissaoCamera();
}
