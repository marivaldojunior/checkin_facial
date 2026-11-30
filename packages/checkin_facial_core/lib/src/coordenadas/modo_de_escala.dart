/// Como o preview encaixa a imagem da câmera na tela. Os nomes seguem o
/// `PreviewView.ScaleType` do CameraX. Os 2 modos mantêm a proporção e
/// centralizam a imagem; a diferença é o que acontece com a sobra.
enum ModoDeEscala {
  /// `FILL_CENTER`: a imagem cobre a tela toda e as bordas que sobram ficam
  /// fora da tela (crop).
  ///
  /// É o modo normal do check-in: não há faixas pretas. Custo: o ML Kit
  /// também vê a área cortada. Um rosto nessa área conta na análise, mas a
  /// pessoa não o vê na tela. A margem da borda da qualidade usa a imagem
  /// inteira, e não a parte visível (veja o ADR 0004).
  preencherCentro,

  /// `FIT_CENTER`: a imagem inteira aparece, com faixas vazias (letterbox)
  /// nos lados ou em cima e embaixo.
  ///
  /// Use quando a pessoa precisa ver tudo o que a análise vê: por exemplo,
  /// para conferir o alinhamento no modo de depuração, ou para entender por
  /// que a qualidade acusa "rosto cortado" com o rosto inteiro na tela.
  ajustarCentro,
}
