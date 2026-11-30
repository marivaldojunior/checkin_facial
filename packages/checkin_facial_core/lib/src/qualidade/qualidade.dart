import '../deteccao/rosto.dart';

/// Motivo da recusa de um frame, com a mensagem para a tela.
///
/// A ordem do enum é a prioridade: a tela mostra o primeiro motivo da lista.
/// A ordem segue o que a pessoa precisa corrigir antes:
///
/// 1. Sem rosto ou com mais de 1 rosto, as outras medidas não valem nada.
/// 2. Com pouca luz, o ML Kit erra a caixa e os ângulos. Corrigir a luz
///    primeiro evita mandar a pessoa se aproximar à toa.
/// 3. O tamanho e o corte vêm antes dos ângulos: um rosto longe ou cortado
///    dá ângulos com mais ruído.
enum MotivoRecusa {
  semRosto('Posicione o rosto na frente da câmera.'),
  maisDeUmRosto('Deixe só uma pessoa na frente da câmera.'),
  poucaLuz('Procure um lugar com mais luz.'),
  rostoPequeno('Aproxime o rosto.'),
  rostoCortado('Centralize o rosto na tela.'),
  rostoVirado('Olhe para a frente.'),
  cabecaInclinada('Deixe a cabeça reta, sem inclinar.'),
  // O X fora do limite quase sempre vem da posição do celular (na altura do
  // peito, a câmera vê o rosto de baixo). Por isso a mensagem fala do
  // celular, e não da cabeça.
  rostoParaCimaOuParaBaixo('Segure o celular na altura dos olhos.');

  const MotivoRecusa(this.mensagem);

  final String mensagem;
}

/// Limites da qualidade da captura. Todos são configuráveis; os padrões são
/// um ponto de partida e precisam de calibração no aparelho.
///
/// As normas de foto de documento (ISO/IEC 19794-5 e ICAO Doc 9303) pedem
/// uma foto frontal tirada por um fotógrafo, com a cabeça quase parada e a
/// luz controlada. Aqui a captura é uma selfie ao vivo, com o celular na mão.
/// Os limites partem dessas normas e ficam mais largos, com o motivo
/// explicado em cada campo.
final class LimitesDeQualidade {
  const LimitesDeQualidade({
    this.fracaoMinimaDoRosto = 0.30,
    this.margemDaBorda = 0.05,
    this.anguloMaximoY = 15,
    this.anguloMaximoZ = 15,
    this.anguloMaximoX = 20,
    this.luminanciaMinima = 60,
    this.framesParaAprovar = 5,
  }) : assert(framesParaAprovar >= 1, 'precisa de pelo menos 1 frame bom');

  /// Largura mínima do rosto, como fração da largura da imagem **em pé**
  /// (`FrameDeRostos.larguraEmPe`).
  ///
  /// Critério: a documentação do ML Kit pede pelo menos 100x100 pixels por
  /// rosto, e 200x200 pixels para o contorno (a Fase 4 usa o contorno para
  /// recortar o rosto). A análise usa 1280x960, ou 960 pixels de largura "em
  /// pé": 0,30 dá cerca de 290 pixels, acima dos 200 com folga. Com o
  /// celular na mão, 0,30 é o rosto a cerca de 40 cm da câmera.
  ///
  /// A fração é da largura, e não da área: o `setMinFaceSize` do ML Kit
  /// também usa a largura, e a área mistura a proporção da imagem.
  ///
  /// Armadilha: se o aparelho cair para uma resolução menor (640x480), 0,30
  /// dá só 144 pixels. Confira a resolução real no aparelho.
  ///
  /// Em paisagem, a largura em pé é 1280: a mesma fração pede um rosto de
  /// cerca de 384 pixels, ou o celular mais perto. O check-in foi pensado em
  /// retrato, e este limite não muda com a rotação.
  final double fracaoMinimaDoRosto;

  /// Distância mínima entre a caixa do rosto e cada borda, como fração do
  /// tamanho da imagem em pé naquele eixo.
  ///
  /// A caixa do ML Kit é justa: vai das sobrancelhas ao queixo e não inclui o
  /// cabelo nem a testa inteira. Uma caixa que encosta na borda quase sempre
  /// quer dizer testa ou queixo cortados. A folga de 5% também evita a
  /// recusa e a aprovação seguidas quando o rosto fica na borda.
  final double margemDaBorda;

  /// Ângulo Y (virar para os lados) máximo, em graus, para os 2 lados.
  ///
  /// Critério: a ISO/IEC 19794-5 pede uma rotação menor que 5° em cada eixo
  /// para a foto frontal. No modo `FAST`, o ângulo do ML Kit varia alguns
  /// graus entre frames com a cabeça parada, e 5° recusaria quase todos os
  /// frames. 15° fica bem abaixo dos 25° do desafio "vire a cabeça", e assim
  /// "de frente" e "virado" não se confundem.
  ///
  /// Este limite não vale durante o desafio "vire a cabeça" (veja
  /// [AvaliadorDeQualidade.avaliar]).
  final double anguloMaximoY;

  /// Ângulo Z (inclinar a cabeça para o ombro) máximo, em graus.
  ///
  /// Critério: o mesmo do [anguloMaximoY]. Uma cabeça inclinada piora o
  /// alinhamento dos olhos, que a comparação de rostos da Fase 4 usa.
  final double anguloMaximoZ;

  /// Ângulo X (olhar para cima ou para baixo) máximo, em graus.
  ///
  /// É mais largo que o Y e o Z de propósito. Quase todo mundo segura o
  /// celular abaixo dos olhos, e a câmera vê o rosto um pouco de baixo: o
  /// X fica alguns graus longe do zero com a pessoa olhando para a tela. Com
  /// o mesmo limite do Y, a recusa seria frequente sem a pessoa fazer nada
  /// de errado. **Confira no aparelho** o X típico na tela de detecção.
  final double anguloMaximoX;

  /// Média mínima do plano Y do frame (0 a 255).
  ///
  /// Critério (calibrar no aparelho): a exposição automática da câmera puxa
  /// a média para perto de 110 a 130 numa sala com luz normal. A média só
  /// cai quando a câmera chega ao limite da exposição, e aí a imagem já tem
  /// muito ruído. 60 é cerca de 1/4 da escala: abaixo disso, a imagem está
  /// escura mesmo com a exposição no máximo, e as probabilidades do ML Kit
  /// (olhos e sorriso) ficam instáveis.
  ///
  /// Muitas câmeras usam a faixa de vídeo (Y de 16 a 235), e o preto fica em
  /// 16, não em 0. Por isso o limite fica longe do zero.
  final double luminanciaMinima;

  /// Frames bons seguidos para a qualidade ficar aprovada.
  ///
  /// É a estabilidade que evita a mensagem piscar: um valor perto do limite
  /// alterna entre bom e ruim a cada frame, e sem esta regra a tela trocaria
  /// a mensagem várias vezes por segundo. No modo `FAST` (de 15 a 30 frames
  /// por segundo), 5 frames são de 170 a 330 ms: curto para a pessoa não
  /// sentir espera, e longo para filtrar um frame isolado com ruído.
  final int framesParaAprovar;
}

/// Resultado da qualidade. É uma `sealed class`: a tela e a prova de vida
/// tratam os 2 casos com um `switch` exaustivo.
sealed class ResultadoQualidade {
  const ResultadoQualidade();
}

/// A qualidade ficou boa por [LimitesDeQualidade.framesParaAprovar] frames
/// seguidos.
final class QualidadeAprovada extends ResultadoQualidade {
  const QualidadeAprovada();
}

/// A captura ainda não está boa.
final class QualidadeRecusada extends ResultadoQualidade {
  const QualidadeRecusada(this.motivos, {this.framesBonsSeguidos = 0});

  /// Os motivos, na ordem de prioridade do [MotivoRecusa]. Nunca é vazia.
  ///
  /// Enquanto os frames bons se acumulam ([framesBonsSeguidos] > 0), a lista
  /// é a do último frame ruim. É de propósito: a tela continua com a mesma
  /// mensagem por alguns frames, em vez de trocar o texto e logo depois
  /// aprovar.
  final List<MotivoRecusa> motivos;

  /// Frames bons desde o último frame ruim. Serve para a tela de depuração.
  final int framesBonsSeguidos;

  /// O motivo que a tela mostra.
  MotivoRecusa get principal => motivos.first;
}

/// Avalia a qualidade da captura frame a frame, com estabilidade.
///
/// Regras da estabilidade:
///
/// - Para **aprovar**: [LimitesDeQualidade.framesParaAprovar] frames bons
///   seguidos.
/// - Para **recusar**: basta 1 frame ruim. A recusa precisa ser imediata,
///   porque a prova de vida usa a aprovação como portão: um frame ruim (com
///   pouca luz, por exemplo) nunca chega ao detector do desafio.
///
/// Essa assimetria já evita o pisca-pisca: depois de 1 frame ruim, a
/// aprovação volta só depois de vários frames bons.
///
/// Alternativa descartada: uma histerese nos limites (um limite para entrar
/// e outro para sair, como os olhos na piscada). Ela pede 2 números por
/// critério (14 no total) e não filtra o ruído que salta entre critérios
/// diferentes. A contagem de frames resolve todos os critérios com 1 número.
final class AvaliadorDeQualidade {
  AvaliadorDeQualidade({this.limites = const LimitesDeQualidade()});

  final LimitesDeQualidade limites;

  static const _inicial = QualidadeRecusada([MotivoRecusa.semRosto]);

  ResultadoQualidade _resultado = _inicial;
  List<MotivoRecusa> _ultimosMotivos = _inicial.motivos;
  int _bonsSeguidos = 0;

  /// O último resultado. Começa recusado, sem rosto.
  ResultadoQualidade get resultado => _resultado;

  /// Avalia um frame e atualiza a estabilidade.
  ///
  /// [permitirGiroLateral] desliga o limite do ângulo Y. A prova de vida usa
  /// isso no desafio "vire a cabeça": sem essa exceção, o próprio movimento
  /// pedido recusaria a qualidade e o desafio nunca terminaria.
  ResultadoQualidade avaliar(
    FrameDeRostos frame, {
    bool permitirGiroLateral = false,
  }) {
    final motivos = motivosDoFrame(
      frame,
      limites,
      permitirGiroLateral: permitirGiroLateral,
    );
    if (motivos.isNotEmpty) {
      _bonsSeguidos = 0;
      _ultimosMotivos = motivos;
      return _resultado = QualidadeRecusada(motivos);
    }
    _bonsSeguidos++;
    return _resultado = _bonsSeguidos >= limites.framesParaAprovar
        ? const QualidadeAprovada()
        : QualidadeRecusada(_ultimosMotivos, framesBonsSeguidos: _bonsSeguidos);
  }

  /// Volta ao estado inicial: a próxima aprovação pede todos os frames bons
  /// de novo.
  void reiniciar() {
    _resultado = _inicial;
    _ultimosMotivos = _inicial.motivos;
    _bonsSeguidos = 0;
  }

  /// Os motivos de recusa de um frame isolado, sem estabilidade. Uma lista
  /// vazia quer dizer frame bom.
  ///
  /// É uma função pura e pública: a tela de depuração mostra os motivos do
  /// frame atual sem criar um avaliador.
  static List<MotivoRecusa> motivosDoFrame(
    FrameDeRostos frame,
    LimitesDeQualidade limites, {
    bool permitirGiroLateral = false,
  }) {
    final motivos = <MotivoRecusa>{};

    // A luz não depende do rosto: um frame escuro e sem rosto mostra os 2
    // motivos. Sem a medida (`null`), não recusa: não dá para afirmar que
    // falta luz.
    final luz = frame.luminanciaMedia;
    if (luz != null && luz < limites.luminanciaMinima) {
      motivos.add(MotivoRecusa.poucaLuz);
    }

    final rosto = frame.principal;
    if (rosto == null) {
      motivos.add(MotivoRecusa.semRosto);
    } else {
      if (frame.rostos.length > 1) motivos.add(MotivoRecusa.maisDeUmRosto);
      // Com mais de 1 rosto, as medidas abaixo são do principal (o maior):
      // a tela de depuração mostra os valores dele.
      motivos.addAll(
        _motivosDoRosto(rosto, frame, limites, permitirGiroLateral),
      );
    }

    // O `Set` não tem ordem de prioridade. A ordem do enum é a prioridade.
    return motivos.toList()..sort((a, b) => a.index.compareTo(b.index));
  }

  static Iterable<MotivoRecusa> _motivosDoRosto(
    Rosto rosto,
    FrameDeRostos frame,
    LimitesDeQualidade limites,
    bool permitirGiroLateral,
  ) sync* {
    // O tamanho em pé, e não o bruto: a caixa do ML Kit está na imagem em
    // pé. Em 90° e 270° (o celular em pé, o caso mais comum), o buffer
    // chega deitado (1280x960) e a imagem em pé tem 960x1280. Com o tamanho
    // bruto, a fração usaria 1280 de largura e recusaria rostos bons, e a
    // margem de baixo usaria 960 e acusaria um corte que não existe.
    //
    // A conta fica aqui, e não no adaptador do app, para o frame continuar
    // com os fatos crus que o `ConversorDeCoordenadas` usa.
    final largura = frame.larguraEmPe;
    final altura = frame.alturaEmPe;
    // Um frame sem tamanho não tem como medir fração nem borda.
    if (largura <= 0 || altura <= 0) return;

    if (rosto.largura / largura < limites.fracaoMinimaDoRosto) {
      yield MotivoRecusa.rostoPequeno;
    }

    // O ML Kit devolve uma caixa que pode passar da imagem (coordenadas
    // negativas ou maiores que o tamanho) quando o rosto está cortado. A
    // comparação com a margem pega os 2 casos.
    final margemX = largura * limites.margemDaBorda;
    final margemY = altura * limites.margemDaBorda;
    if (rosto.esquerda < margemX ||
        rosto.topo < margemY ||
        rosto.direita > largura - margemX ||
        rosto.base > altura - margemY) {
      yield MotivoRecusa.rostoCortado;
    }

    if (!permitirGiroLateral && rosto.anguloY.abs() > limites.anguloMaximoY) {
      yield MotivoRecusa.rostoVirado;
    }
    if (rosto.anguloZ.abs() > limites.anguloMaximoZ) {
      yield MotivoRecusa.cabecaInclinada;
    }
    if (rosto.anguloX.abs() > limites.anguloMaximoX) {
      yield MotivoRecusa.rostoParaCimaOuParaBaixo;
    }
  }
}
