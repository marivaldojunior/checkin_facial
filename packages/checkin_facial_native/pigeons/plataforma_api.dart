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

/// `scaleType` do `PreviewView`: `FILL_CENTER` ou `FIT_CENTER`.
enum ModoDeEscalaMsg { preencherCentro, ajustarCentro }

/// Retângulo em pixels da imagem analisada, já na orientação "em pé"
/// (o ML Kit devolve as caixas depois de aplicar a rotação do frame).
class RetanguloMsg {
  RetanguloMsg({
    required this.esquerda,
    required this.topo,
    required this.direita,
    required this.base,
  });

  double esquerda;
  double topo;
  double direita;
  double base;
}

/// Ponto do contorno, no mesmo referencial em pé das caixas.
class PontoMsg {
  PontoMsg({required this.x, required this.y});

  double x;
  double y;
}

/// Rosto detectado pelo ML Kit Face Detection.
class RostoMsg {
  RostoMsg({
    required this.retangulo,
    required this.anguloX,
    required this.anguloY,
    required this.anguloZ,
    required this.contorno,
    this.probabilidadeSorriso,
    this.probabilidadeOlhoEsquerdoAberto,
    this.probabilidadeOlhoDireitoAberto,
    this.idDeRastreio,
  });

  RetanguloMsg retangulo;

  /// Ângulos de Euler em graus (veja a explicação no `_core`).
  double anguloX;
  double anguloY;
  double anguloZ;

  /// Contorno do rosto (o ML Kit só calcula para o rosto principal).
  List<PontoMsg> contorno;
  double? probabilidadeSorriso;
  double? probabilidadeOlhoEsquerdoAberto;
  double? probabilidadeOlhoDireitoAberto;
  int? idDeRastreio;
}

/// Resultado da detecção de um frame, com os fatos crus da câmera. O Dart
/// faz toda a conta de coordenadas e o tamanho em pé com estes dados.
class FrameDeRostosMsg {
  FrameDeRostosMsg({
    required this.larguraBruta,
    required this.alturaBruta,
    required this.rotacaoGraus,
    required this.lenteFrontal,
    required this.larguraPreview,
    required this.alturaPreview,
    required this.rostos,
    required this.timestampMs,
    required this.luminanciaMedia,
  });

  /// Tamanho do buffer como o sensor entrega (`ImageProxy.width/height`),
  /// sem rotação.
  int larguraBruta;
  int alturaBruta;

  /// `ImageInfo.rotationDegrees`: 0, 90, 180 ou 270, no sentido horário.
  int rotacaoGraus;

  /// A lente do vínculo que capturou este frame.
  bool lenteFrontal;

  /// Resolução do stream do Preview, no referencial do sensor. É nula até o
  /// CameraX terminar o vínculo.
  int? larguraPreview;
  int? alturaPreview;

  List<RostoMsg> rostos;
  int timestampMs;

  /// Média do plano Y do frame, de 0 a 255 (Fase 3). Vai crua: o limite de
  /// "pouca luz" fica no Dart.
  double luminanciaMedia;
}

/// Métodos que o Dart chama no Kotlin. Cada fase adiciona métodos aqui.
@HostApi()
abstract class PlataformaHostApi {
  StatusPermissaoMsg statusPermissaoCamera();

  @async
  StatusPermissaoMsg solicitarPermissaoCamera();

  /// Para de analisar os frames. O preview continua.
  void pausarAnalise();

  void retomarAnalise();

  /// Escolhe a lente. Com o preview na tela, o Kotlin abre a câmera de novo.
  /// Este app usa sempre a frontal e só chama este método para sincronizar.
  void usarLenteFrontal(bool frontal);

  /// Muda o `scaleType` do preview atual e dos próximos.
  void usarModoDeEscala(ModoDeEscalaMsg modo);
}

/// Resultado da detecção de cada frame analisado, do Kotlin para o Dart.
@EventChannelApi()
abstract class PlataformaEventApi {
  FrameDeRostosMsg frames();
}
