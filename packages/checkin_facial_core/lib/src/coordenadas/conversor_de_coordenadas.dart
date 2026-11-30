import 'dart:math' as math;

import '../deteccao/rosto.dart';
import 'geometria.dart';
import 'modo_de_escala.dart';
import 'rotacao_da_imagem.dart';

/// Leva pontos e retângulos da imagem analisada até a tela do preview.
///
/// É uma cópia da conta da Fase 2 do App 2 (tradutor_visual). A explicação
/// completa está no ADR 0002 de lá; o que muda no rosto está no ADR 0004
/// deste app.
///
/// A conta repete, na mesma ordem, o que o `PreviewView` faz com o preview:
///
/// ```text
///  1. bruto  → em pé : gira o buffer pela rotação do frame (sentido horário)
///  2. em pé  → espelho: inverte o eixo X da imagem em pé (só na frontal)
///  3. espelho → tela  : escala e centraliza (FILL_CENTER ou FIT_CENTER)
/// ```
///
/// Armadilha do espelho: ele vem **depois** da rotação. O `PreviewView`
/// espelha a imagem já girada, na horizontal da tela. Se você espelhar o X do
/// buffer bruto (antes de girar), em 90° e 270° o espelho cai no eixo
/// vertical da tela, e o contorno do rosto fica de cabeça para baixo. A base
/// antiga deste app espelhava o X da tela no fim, o que só acertava em FILL e
/// com o tamanho em pé já trocado pelo Kotlin.
///
/// As caixas e os contornos do ML Kit já estão no referencial em pé (passo
/// 1 feito pelo ML Kit). Por isso eles entram pelo [pontoEmPeParaTela] e pelo
/// [paraTela]. O passo 1 só serve para os cantos do buffer bruto (modo de
/// depuração).
///
/// Exemplo (FILL_CENTER, frontal em pé):
///
/// ```text
///  buffer 640x480, rotação 270 → em pé 480x640      tela 400x900
///  escala = max(400/480, 900/640) = 1,40625
///  imagem na tela = 675x900  →  sobram 275 px na largura
///  deslocamento X = (400 - 675) / 2 = -137,5  (as bordas laterais somem)
/// ```
///
/// Pré-requisito: o preview e a imagem analisada mostram o mesmo campo de
/// visão (mesma proporção). O `CameraController` do Kotlin configura os 2 em
/// 4:3 por esse motivo.
final class ConversorDeCoordenadas {
  const ConversorDeCoordenadas({
    required this.larguraBruta,
    required this.alturaBruta,
    required this.larguraTela,
    required this.alturaTela,
    this.rotacao = RotacaoDaImagem.graus0,
    this.espelhar = false,
    this.modo = ModoDeEscala.preencherCentro,
  });

  /// Conversor para um frame de rostos. O espelho vem da lente **do frame**,
  /// e não de uma constante do app. Assim o conversor vale para qualquer
  /// lente, e o teste do espelho usa o mesmo caminho do aparelho.
  factory ConversorDeCoordenadas.paraFrame(
    FrameDeRostos frame, {
    required double larguraTela,
    required double alturaTela,
    ModoDeEscala modo = ModoDeEscala.preencherCentro,
  }) => ConversorDeCoordenadas(
    larguraBruta: frame.larguraBruta,
    alturaBruta: frame.alturaBruta,
    larguraTela: larguraTela,
    alturaTela: alturaTela,
    rotacao: frame.rotacao,
    espelhar: frame.lente.espelhaPreview,
    modo: modo,
  );

  /// Tamanho do buffer como o sensor entrega (`ImageProxy.width/height`).
  final double larguraBruta;
  final double alturaBruta;

  /// Tamanho do widget do preview. Qualquer unidade serve (dp ou px), desde
  /// que o desenho use a mesma.
  final double larguraTela;
  final double alturaTela;

  final RotacaoDaImagem rotacao;

  /// Inverte o eixo X da imagem em pé (câmera frontal).
  final bool espelhar;

  final ModoDeEscala modo;

  double get larguraEmPe => rotacao.trocaLados ? alturaBruta : larguraBruta;

  double get alturaEmPe => rotacao.trocaLados ? larguraBruta : alturaBruta;

  /// `FILL_CENTER` usa a maior escala (a imagem cobre a tela). `FIT_CENTER`
  /// usa a menor (a imagem cabe inteira na tela).
  double get escala {
    final emX = larguraTela / larguraEmPe;
    final emY = alturaTela / alturaEmPe;
    return switch (modo) {
      ModoDeEscala.preencherCentro => math.max(emX, emY),
      ModoDeEscala.ajustarCentro => math.min(emX, emY),
    };
  }

  /// Negativo em FILL_CENTER (a imagem passa da tela), positivo ou zero em
  /// FIT_CENTER (faixas vazias).
  double get deslocamentoX => (larguraTela - larguraEmPe * escala) / 2;

  double get deslocamentoY => (alturaTela - alturaEmPe * escala) / 2;

  /// A área da tela, para testar se algo ficou visível.
  Retangulo get tela => Retangulo(0, 0, larguraTela, alturaTela);

  /// Onde a imagem analisada inteira cai na tela. Em FILL_CENTER, ela passa
  /// das bordas da tela.
  Retangulo get areaDaImagemNaTela =>
      paraTela(Retangulo(0, 0, larguraEmPe, alturaEmPe));

  /// Passo 1: gira um ponto do buffer bruto para a imagem em pé.
  ///
  /// Num giro horário de 90°, o topo do buffer vira o lado direito: o canto
  /// bruto (0, 0) vai para (alturaBruta, 0). É a mesma regra que a
  /// documentação do `MlKitAnalyzer` cita: em 90°, o (0, 0) do ML Kit é o
  /// pixel (0, altura) do buffer.
  Ponto pontoBrutoParaEmPe(Ponto bruto) => switch (rotacao) {
    RotacaoDaImagem.graus0 => bruto,
    RotacaoDaImagem.graus90 => Ponto(alturaBruta - bruto.y, bruto.x),
    RotacaoDaImagem.graus180 => Ponto(
      larguraBruta - bruto.x,
      alturaBruta - bruto.y,
    ),
    RotacaoDaImagem.graus270 => Ponto(bruto.y, larguraBruta - bruto.x),
  };

  /// Passos 2 e 3: leva um ponto da imagem em pé (o referencial das caixas
  /// e dos contornos do ML Kit) para a tela.
  Ponto pontoEmPeParaTela(Ponto emPe) {
    final x = espelhar ? larguraEmPe - emPe.x : emPe.x;
    return Ponto(x * escala + deslocamentoX, emPe.y * escala + deslocamentoY);
  }

  /// Os 3 passos: leva um ponto do buffer bruto para a tela.
  Ponto pontoBrutoParaTela(Ponto bruto) =>
      pontoEmPeParaTela(pontoBrutoParaEmPe(bruto));

  /// Leva uma caixa da imagem em pé (por exemplo, do ML Kit) para a tela.
  ///
  /// Converte os 2 cantos opostos e monta o retângulo de novo, porque o
  /// espelho troca a esquerda com a direita.
  Retangulo paraTela(Retangulo emPe) => Retangulo.entre(
    pontoEmPeParaTela(emPe.superiorEsquerdo),
    pontoEmPeParaTela(emPe.inferiorDireito),
  );

  /// Leva o contorno do rosto (pontos em pé) para a tela, ponto a ponto.
  ///
  /// O contorno precisa da mesma conta da caixa. Converter só a caixa e
  /// desenhar o contorno com outra regra deixa os 2 desalinhados em
  /// paisagem. O espelho inverte o sentido do polígono (horário vira
  /// anti-horário), mas isso não muda o desenho de um contorno fechado.
  List<Ponto> contornoParaTela(List<Ponto> contornoEmPe) => [
    for (final ponto in contornoEmPe) pontoEmPeParaTela(ponto),
  ];

  /// Leva uma caixa do buffer bruto para a tela. A rotação também troca os
  /// lados de lugar, e o [Retangulo.entre] corrige a ordem.
  Retangulo retanguloBrutoParaTela(Retangulo bruto) => Retangulo.entre(
    pontoBrutoParaTela(bruto.superiorEsquerdo),
    pontoBrutoParaTela(bruto.inferiorDireito),
  );

  /// `true` se uma parte de [naTela] aparece na tela. Em FILL_CENTER, as
  /// caixas da área cortada dão `false`.
  bool visivel(Retangulo naTela) => naTela.sobrepoe(tela);
}
