import 'dart:async';

import '../deteccao/rosto.dart';
import '../prova_de_vida/prova_de_vida.dart';
import '../qualidade/qualidade.dart';
import 'cadastro.dart';
import 'captura.dart';
import 'comparacao.dart';
import 'embedding.dart';
import 'gerador_de_embedding.dart';

/// Parâmetros da etapa de captura, depois da prova de vida.
final class ParametrosDaCaptura {
  const ParametrosDaCaptura({
    this.amostrasNoCadastro = 3,
    this.prazoDaCaptura = const Duration(seconds: 15),
    this.tempoMaximoPorCaptura = const Duration(seconds: 3),
    this.tentativas = 5,
    this.consistenciaMinimaDoCadastro = ComparadorDeRostos.limiarPadrao,
  }) : assert(amostrasNoCadastro >= 1, 'pelo menos 1 amostra'),
       assert(tentativas >= 1, 'pelo menos 1 tentativa');

  /// 3 amostras: com 1, uma captura ruim vira o cadastro inteiro. Com 3, a
  /// média tira o ruído e a [consistenciaMinimaDoCadastro] pega a amostra
  /// ruim. Mais de 3 deixa o cadastro lento e não muda muito a média, porque
  /// as amostras vêm da mesma sessão. O check-in usa sempre 1 amostra.
  final int amostrasNoCadastro;

  /// Tempo máximo entre o fim da prova de vida e a última amostra.
  ///
  /// Sem prazo, uma pessoa poderia passar na prova e depois mostrar uma foto
  /// com calma. 15 s dão para 3 amostras (cada uma pede os frames de
  /// estabilidade da qualidade, cerca de 0,3 s) e para voltar a olhar de
  /// frente depois do desafio "vire a cabeça".
  final Duration prazoDaCaptura;

  /// Espera máxima pela resposta do nativo. O Kotlin responde no próximo
  /// frame (cerca de 50 ms). Sem resposta (câmera fechada, por exemplo), a
  /// tentativa conta como falha, em vez de travar o fluxo.
  final Duration tempoMaximoPorCaptura;

  /// Capturas ruins seguidas (sem olhos, frame fora da qualidade, falha do
  /// nativo) antes de o fluxo desistir.
  final int tentativas;

  /// Menor similaridade aceita entre 2 amostras do cadastro (veja
  /// `Cadastro.consistencia`). O padrão é o limiar da comparação: se 2
  /// amostras da mesma sessão não passam no limiar entre si, o check-in com
  /// uma delas também não passaria.
  final double consistenciaMinimaDoCadastro;
}

/// Motivo do fim do fluxo sem resultado.
enum MotivoDaFalha {
  provaDeVidaReprovada('A prova de vida foi reprovada.'),
  maisDeUmRosto('Apareceu mais de um rosto na câmera.'),
  rostoTrocado('O rosto mudou depois da prova de vida.'),
  tempoEsgotado('O tempo para a captura acabou.'),
  capturaFalhou('Não foi possível capturar o rosto. Tente com mais luz.'),
  cadastroInconsistente(
    'As amostras ficaram diferentes entre si. Tente de novo, parado e de '
    'frente.',
  ),
  falhaNoModelo('O modelo falhou ao processar o rosto.'),
  falhaAoSalvar('Não foi possível guardar o cadastro.');

  const MotivoDaFalha(this.mensagem);

  final String mensagem;
}

/// Estados do fluxo biométrico. É uma `sealed class`: a tela trata todos os
/// casos com um `switch` exaustivo.
sealed class EstadoDoFluxo {
  const EstadoDoFluxo();
}

/// A prova de vida (com a qualidade como portão) está em andamento.
final class FluxoNaProvaDeVida extends EstadoDoFluxo {
  const FluxoNaProvaDeVida(this.prova);

  final EstadoProvaDeVida prova;
}

/// A prova passou. O fluxo espera a qualidade ficar estável de novo antes
/// de cada captura.
final class FluxoPosicionando extends EstadoDoFluxo {
  const FluxoPosicionando(
    this.qualidade, {
    required this.amostra,
    required this.total,
  });

  final QualidadeRecusada qualidade;

  /// A amostra que vem a seguir, de 1 a [total].
  final int amostra;
  final int total;
}

/// O pedido de recorte foi para o nativo, ou o modelo está gerando o
/// embedding desta amostra.
final class FluxoCapturando extends EstadoDoFluxo {
  const FluxoCapturando({required this.amostra, required this.total});

  final int amostra;
  final int total;
}

final class FluxoCadastrado extends EstadoDoFluxo {
  const FluxoCadastrado(this.cadastro);

  final Cadastro cadastro;
}

final class FluxoComparado extends EstadoDoFluxo {
  const FluxoComparado(this.resultado);

  final ResultadoDaComparacao resultado;
}

final class FluxoFalhou extends EstadoDoFluxo {
  const FluxoFalhou(this.motivo, {this.reprovacao});

  final MotivoDaFalha motivo;

  /// O motivo da prova de vida, quando [motivo] é
  /// [MotivoDaFalha.provaDeVidaReprovada].
  final MotivoReprovacao? reprovacao;
}

/// Máquina de estados do cadastro e do check-in:
///
/// ```text
///  qualidade → prova de vida → posicionar → capturar → embedding
///      └──────── ProvaDeVida ──────┘    └── repete N vezes ──┘
///                                         → cadastrar (N = 3)
///                                         → comparar  (N = 1)
/// ```
///
/// O cadastro também passa pela prova de vida. É no cadastro que o rosto
/// fica ligado à pessoa: sem a prova, uma foto de outra pessoa viraria o
/// cadastro.
///
/// Uso: chame [processar] a cada frame e [verificarPrazo] num timer, como
/// na `ProvaDeVida`. A captura e o modelo são assíncronos: os estados novos
/// chegam por [mudancas]. Chame [encerrar] ao sair da tela.
///
/// Segurança entre as etapas: depois da prova, o fluxo continua a olhar os
/// frames. Mais de 1 rosto ou outro `idDeRastreio` encerram o fluxo, com a
/// mesma regra da `ProvaDeVida`. O frame da captura passa de novo pelas
/// mesmas regras e pela qualidade.
final class FluxoBiometrico {
  FluxoBiometrico.cadastro({
    required ProvaDeVida prova,
    required CapturadorDeRosto capturador,
    required GeradorDeEmbedding gerador,
    required RepositorioDeCadastro repositorio,
    required DateTime consentimentoEm,
    ParametrosDaCaptura parametros = const ParametrosDaCaptura(),
    LimitesDeQualidade limites = const LimitesDeQualidade(),
    DateTime Function()? relogio,
  }) : this._(
         prova: prova,
         capturador: capturador,
         gerador: gerador,
         repositorio: repositorio,
         consentimentoEm: consentimentoEm,
         comparador: const ComparadorDeRostos(),
         parametros: parametros,
         limites: limites,
         relogio: relogio,
       );

  FluxoBiometrico.checkin({
    required ProvaDeVida prova,
    required CapturadorDeRosto capturador,
    required GeradorDeEmbedding gerador,
    required RepositorioDeCadastro repositorio,
    ComparadorDeRostos comparador = const ComparadorDeRostos(),
    ParametrosDaCaptura parametros = const ParametrosDaCaptura(),
    LimitesDeQualidade limites = const LimitesDeQualidade(),
    DateTime Function()? relogio,
  }) : this._(
         prova: prova,
         capturador: capturador,
         gerador: gerador,
         repositorio: repositorio,
         consentimentoEm: null,
         comparador: comparador,
         parametros: parametros,
         limites: limites,
         relogio: relogio,
       );

  FluxoBiometrico._({
    required ProvaDeVida prova,
    required this._capturador,
    required this._gerador,
    required this._repositorio,
    required this._consentimentoEm,
    required this._comparador,
    required this.parametros,
    required this._limites,
    required DateTime Function()? relogio,
  }) : _prova = prova,
       _relogio = relogio ?? DateTime.now,
       _estado = FluxoNaProvaDeVida(prova.estado);

  final ProvaDeVida _prova;
  final CapturadorDeRosto _capturador;
  final GeradorDeEmbedding _gerador;
  final RepositorioDeCadastro _repositorio;
  final ComparadorDeRostos _comparador;
  final LimitesDeQualidade _limites;
  final DateTime Function() _relogio;
  final ParametrosDaCaptura parametros;

  /// Só o cadastro tem a data do consentimento.
  final DateTime? _consentimentoEm;

  // `sync: true`: o estado novo chega ao ouvinte dentro do [processar]. A
  // tela e os testes veem a mudança sem esperar uma microtarefa.
  final _mudancas = StreamController<EstadoDoFluxo>.broadcast(sync: true);

  EstadoDoFluxo _estado;
  final _amostras = <Embedding>[];
  AvaliadorDeQualidade _qualidade = AvaliadorDeQualidade();
  DateTime? _prazo;
  int? _idDoRosto;
  int _falhasDeCaptura = 0;

  /// Número da captura atual. Uma resposta assíncrona de uma captura antiga
  /// (o fluxo já falhou ou foi encerrado) é descartada.
  int _geracao = 0;
  bool _encerrado = false;

  bool get cadastro => _consentimentoEm != null;

  /// Amostras pedidas: 3 no cadastro (padrão), 1 no check-in.
  int get totalDeAmostras => cadastro ? parametros.amostrasNoCadastro : 1;

  EstadoDoFluxo get estado => _estado;

  /// Todos os estados novos, inclusive os que vêm da captura e do modelo.
  Stream<EstadoDoFluxo> get mudancas => _mudancas.stream;

  EstadoDoFluxo processar(FrameDeRostos frame) {
    switch (_estado) {
      case FluxoNaProvaDeVida():
        final prova = _prova.processar(frame);
        // Um frame aceito pela prova é do rosto da prova. O ID dele vira a
        // referência das etapas seguintes (a prova não expõe o dela).
        if (prova is! AguardandoRosto && prova is! Reprovado) {
          _idDoRosto ??= frame.principal?.idDeRastreio;
        }
        _aposProva(prova);
      case FluxoPosicionando():
        if (_falhaDeSeguranca(frame) case final motivo?) {
          _falhar(motivo);
        } else if (_prazoVencido()) {
          _falhar(MotivoDaFalha.tempoEsgotado);
        } else {
          switch (_qualidade.avaliar(frame)) {
            case QualidadeRecusada recusada:
              _mudar(_posicionando(recusada));
            case QualidadeAprovada():
              _iniciarCaptura();
          }
        }
      case FluxoCapturando():
        // Os frames continuam a chegar durante a captura. Eles não decidem
        // nada, mas um segundo rosto ainda encerra o fluxo.
        if (_falhaDeSeguranca(frame) case final motivo?) _falhar(motivo);
      case FluxoCadastrado() || FluxoComparado() || FluxoFalhou():
        break;
    }
    return _estado;
  }

  /// Confere os prazos sem frame novo. Chame num timer.
  EstadoDoFluxo verificarPrazo() {
    switch (_estado) {
      case FluxoNaProvaDeVida():
        _aposProva(_prova.verificarPrazo());
      case FluxoPosicionando() || FluxoCapturando():
        if (_prazoVencido()) _falhar(MotivoDaFalha.tempoEsgotado);
      case FluxoCadastrado() || FluxoComparado() || FluxoFalhou():
        break;
    }
    return _estado;
  }

  /// Descarta as respostas que ainda vão chegar e fecha [mudancas].
  Future<void> encerrar() async {
    _encerrado = true;
    _geracao++;
    await _mudancas.close();
  }

  void _aposProva(EstadoProvaDeVida prova) {
    switch (prova) {
      case Aprovado():
        _prazo = _relogio().add(parametros.prazoDaCaptura);
        _posicionar();
      case Reprovado(:final motivo):
        _falhar(MotivoDaFalha.provaDeVidaReprovada, reprovacao: motivo);
      case AguardandoRosto() || DesafioEmAndamento() || DesafioPausado():
        _mudar(FluxoNaProvaDeVida(prova));
    }
  }

  /// Volta a esperar a qualidade estável, com um avaliador **novo**.
  ///
  /// O avaliador novo pede todos os frames de estabilidade de novo. Isso
  /// espaça as amostras do cadastro (cerca de 0,3 s entre elas) sem um
  /// timer. Logo depois da prova, a pessoa pode estar com a cabeça virada
  /// (desafio "vire a cabeça"). Por isso a mensagem inicial é "olhe para a
  /// frente".
  void _posicionar([
    QualidadeRecusada qualidade = const QualidadeRecusada([
      MotivoRecusa.rostoVirado,
    ]),
  ]) {
    _qualidade = AvaliadorDeQualidade(limites: _limites);
    _mudar(_posicionando(qualidade));
  }

  FluxoPosicionando _posicionando(QualidadeRecusada qualidade) =>
      FluxoPosicionando(
        qualidade,
        amostra: _amostras.length + 1,
        total: totalDeAmostras,
      );

  void _iniciarCaptura() {
    final geracao = ++_geracao;
    _mudar(
      FluxoCapturando(amostra: _amostras.length + 1, total: totalDeAmostras),
    );
    unawaited(_capturar(geracao));
  }

  Future<void> _capturar(int geracao) async {
    final CapturaDoRosto captura;
    try {
      captura = await _capturador
          .capturar(
            PedidoDeRecorte(
              tamanho: _gerador.tamanhoDeEntrada,
              gabarito: _gerador.gabarito,
            ),
          )
          .timeout(parametros.tempoMaximoPorCaptura);
    } on Object {
      // `FalhaNaCaptura`, `TimeoutException` ou um erro inesperado do
      // adaptador. Todos contam como tentativa. Sem este `catch` amplo, o
      // erro escaparia do `unawaited` e o fluxo ficaria parado em
      // `FluxoCapturando` até o prazo vencer.
      return _capturaRuim(geracao, const []);
    }
    if (!_valida(geracao)) return;

    final frame = captura.frame;
    if (_falhaDeSeguranca(frame) case final motivo?) return _falhar(motivo);
    // O frame da captura não passou pelo avaliador estável: ele chegou
    // depois do último frame aprovado. Por isso confere de novo, sem a
    // estabilidade.
    final motivos = AvaliadorDeQualidade.motivosDoFrame(frame, _limites);
    final recorte = captura.recorte;
    if (motivos.isNotEmpty || recorte == null) {
      // Sem recorte com o frame bom: o ML Kit não achou os 2 olhos. Quase
      // sempre é o rosto de lado ou um olho coberto.
      return _capturaRuim(
        geracao,
        motivos.isEmpty ? const [MotivoRecusa.rostoVirado] : motivos,
      );
    }

    final Embedding embedding;
    try {
      embedding = (await _gerador.gerar(recorte)).normalizado();
    } on Object {
      if (_valida(geracao)) _falhaNoModelo();
      return;
    }
    if (!_valida(geracao)) return;

    _amostras.add(embedding);
    if (_amostras.length < totalDeAmostras) return _posicionar();
    await _concluir(geracao);
  }

  void _capturaRuim(int geracao, List<MotivoRecusa> motivos) {
    if (!_valida(geracao)) return;
    if (++_falhasDeCaptura >= parametros.tentativas) {
      return _falhar(MotivoDaFalha.capturaFalhou);
    }
    _posicionar(
      QualidadeRecusada(
        motivos.isEmpty ? const [MotivoRecusa.semRosto] : motivos,
      ),
    );
  }

  Future<void> _concluir(int geracao) async {
    final consentimentoEm = _consentimentoEm;
    if (consentimentoEm != null) {
      if (Cadastro.consistencia(_amostras) <
          parametros.consistenciaMinimaDoCadastro) {
        return _falhar(MotivoDaFalha.cadastroInconsistente);
      }
      final novo = Cadastro.dasAmostras(
        _amostras,
        idDoModelo: _gerador.idDoModelo,
        criadoEm: _relogio(),
        consentimentoEm: consentimentoEm,
      );
      try {
        await _repositorio.salvar(novo);
      } on Object {
        if (_valida(geracao)) _falhar(MotivoDaFalha.falhaAoSalvar);
        return;
      }
      if (_valida(geracao)) _mudar(FluxoCadastrado(novo));
      return;
    }

    ResultadoDaComparacao resultado;
    try {
      resultado = _comparador.comparar(
        _amostras.single,
        await _repositorio.ler(),
        idDoModelo: _gerador.idDoModelo,
      );
    } on Object {
      // O cadastro existe, mas não abre (formato errado, ou a chave do
      // Keystore foi perdida numa restauração de backup).
      resultado = const ComparacaoIndisponivel(
        MotivoDaIndisponibilidade.cadastroIlegivel,
      );
    }
    if (_valida(geracao)) _mudar(FluxoComparado(resultado));
  }

  /// No check-in, a falha do modelo é um resultado "indisponível", e não uma
  /// falha da pessoa. No cadastro, o fluxo para.
  void _falhaNoModelo() => cadastro
      ? _falhar(MotivoDaFalha.falhaNoModelo)
      : _mudar(
          const FluxoComparado(
            ComparacaoIndisponivel(MotivoDaIndisponibilidade.falhaNoModelo),
          ),
        );

  /// Mesma regra da `ProvaDeVida`: compara o ID só quando os 2 lados têm ID
  /// (o ML Kit pode mandar `null` com o contorno ligado).
  MotivoDaFalha? _falhaDeSeguranca(FrameDeRostos frame) {
    if (frame.rostos.length > 1) return MotivoDaFalha.maisDeUmRosto;
    final atual = frame.principal?.idDeRastreio;
    final referencia = _idDoRosto;
    if (referencia == null) {
      _idDoRosto = atual;
      return null;
    }
    return atual != null && atual != referencia
        ? MotivoDaFalha.rostoTrocado
        : null;
  }

  bool _prazoVencido() {
    final prazo = _prazo;
    return prazo != null && !_relogio().isBefore(prazo);
  }

  bool _valida(int geracao) =>
      !_encerrado && geracao == _geracao && _estado is FluxoCapturando;

  void _falhar(MotivoDaFalha motivo, {MotivoReprovacao? reprovacao}) =>
      _mudar(FluxoFalhou(motivo, reprovacao: reprovacao));

  void _mudar(EstadoDoFluxo estado) {
    if (_encerrado) return;
    _estado = estado;
    _mudancas.add(estado);
  }
}
