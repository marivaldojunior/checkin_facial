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

/// Pedido de recorte do rosto (Fase 4). O Dart conhece o modelo: por isso
/// o tamanho da entrada e o gabarito dos olhos vêm daqui, e não do Kotlin.
class PedidoDeRecorteMsg {
  PedidoDeRecorteMsg({
    required this.tamanho,
    required this.xOlhoDireitoDaPessoa,
    required this.xOlhoEsquerdoDaPessoa,
    required this.yDosOlhos,
  });

  /// Lado do recorte quadrado, em pixels (112 no MobileFaceNet).
  int tamanho;

  /// Posição dos olhos no recorte, como fração do lado. "Direito" e
  /// "esquerdo" são os olhos da pessoa, como no ML Kit.
  double xOlhoDireitoDaPessoa;
  double xOlhoEsquerdoDaPessoa;
  double yDosOlhos;
}

/// Resultado da captura: o frame (os fatos crus da detecção, para o Dart
/// conferir a qualidade e o ID) e o rosto principal recortado.
class CapturaDeRostoMsg {
  CapturaDeRostoMsg({required this.frame, required this.tamanho, this.rgb});

  FrameDeRostosMsg frame;

  /// Bytes RGB crus, linha a linha, `tamanho * tamanho * 3`. É nulo quando
  /// o frame não tem rosto ou o ML Kit não achou o contorno dos 2 olhos.
  Uint8List? rgb;
  int tamanho;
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

  /// Recorta e alinha o rosto principal do **próximo** frame analisado
  /// (Fase 4). Responde uma vez só. Falha com um `PlatformException` se a
  /// análise for pausada ou se outro pedido chegar antes da resposta.
  @async
  CapturaDeRostoMsg capturarRosto(PedidoDeRecorteMsg pedido);
}

/// Resultado da detecção de cada frame analisado, do Kotlin para o Dart.
@EventChannelApi()
abstract class PlataformaEventApi {
  FrameDeRostosMsg frames();
}
