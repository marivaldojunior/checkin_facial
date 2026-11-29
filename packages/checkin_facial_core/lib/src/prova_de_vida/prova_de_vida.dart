import 'dart:math' as math;

import '../biometria/biometria.dart';
import '../deteccao/rosto.dart';
import '../qualidade/qualidade.dart';
import 'detector_de_desafio.dart';

/// Motivo da reprovação, com o texto para a tela.
enum MotivoReprovacao {
  tempoEsgotado('O tempo do desafio acabou.'),
  rostoTrocado('O rosto mudou no meio da prova.'),
  maisDeUmRosto('Apareceu mais de um rosto na câmera.'),
  qualidadeInsuficiente('A imagem ficou ruim por muito tempo.');

  const MotivoReprovacao(this.descricao);

  final String descricao;
}

/// Estados da prova de vida. É uma `sealed class`: a tela precisa tratar
/// todos os casos, e o compilador avisa quando um caso novo aparece.
sealed class EstadoProvaDeVida {
  const EstadoProvaDeVida();
}

/// Antes do primeiro desafio. Ainda não tem prazo: o tempo só começa quando
/// o desafio aparece na tela, para a pessoa ter o prazo inteiro.
///
/// A prova só começa com a qualidade aprovada (Fase 3). Até lá, [qualidade]
/// diz o que a pessoa precisa corrigir.
final class AguardandoRosto extends EstadoProvaDeVida {
  const AguardandoRosto({
    this.qualidade = const QualidadeRecusada([MotivoRecusa.semRosto]),
  });

  final QualidadeRecusada qualidade;

  /// `true` quando o último frame tinha mais de 1 rosto. Antes do início isso
  /// não reprova, só pede para ficar uma pessoa na frente da câmera.
  bool get maisDeUmRosto =>
      qualidade.motivos.contains(MotivoRecusa.maisDeUmRosto);
}

final class DesafioEmAndamento extends EstadoProvaDeVida {
  const DesafioEmAndamento({
    required this.desafio,
    required this.numero,
    required this.total,
    required this.prazo,
    required this.tempoRestante,
  });

  final Desafio desafio;

  /// Posição do desafio, de 1 a [total].
  final int numero;
  final int total;

  /// Momento-limite para concluir o desafio, no relógio da [ProvaDeVida].
  final DateTime prazo;

  /// Calculado quando o estado é criado. A tela recebe um estado novo a cada
  /// [ProvaDeVida.verificarPrazo], e assim mostra a contagem regressiva.
  final Duration tempoRestante;

  /// Desafios já concluídos, de 0 a [total] - 1.
  int get concluidos => numero - 1;
}

/// O desafio parou porque a qualidade caiu (Fase 3). O prazo do desafio fica
/// congelado e o progresso parcial do desafio é descartado. Veja o ADR 0003.
final class DesafioPausado extends EstadoProvaDeVida {
  const DesafioPausado({
    required this.desafio,
    required this.numero,
    required this.total,
    required this.tempoRestante,
    required this.pausaRestante,
    required this.qualidade,
  });

  final Desafio desafio;
  final int numero;
  final int total;

  /// O tempo do desafio na hora da pausa. Ele não diminui durante a pausa.
  final Duration tempoRestante;

  /// Quanto ainda resta do limite de pausa da prova inteira. Quando chega a
  /// zero, a prova reprova por [MotivoReprovacao.qualidadeInsuficiente].
  final Duration pausaRestante;

  /// O que a pessoa precisa corrigir para o desafio voltar.
  final QualidadeRecusada qualidade;

  int get concluidos => numero - 1;
}

final class Aprovado extends EstadoProvaDeVida {
  const Aprovado(this.desafios);

  /// Os desafios feitos, na ordem sorteada.
  final List<Desafio> desafios;
}

final class Reprovado extends EstadoProvaDeVida {
  const Reprovado(this.motivo, {this.desafio});

  final MotivoReprovacao motivo;

  /// O desafio em andamento na hora da reprovação.
  final Desafio? desafio;
}

/// Máquina de estados da prova de vida: 3 desafios em ordem aleatória, com
/// prazo para cada um.
///
/// Uso: chame [processar] a cada frame e [verificarPrazo] num timer (o prazo
/// precisa vencer mesmo se a câmera parar de mandar frames). Para começar de
/// novo, crie outra instância.
///
/// O [random] e o [relogio] são injetáveis: os testes usam uma semente fixa e
/// um relógio manual, e o resultado fica igual em toda execução.
///
/// A qualidade (Fase 3) é um portão: a prova só começa e só continua com a
/// qualidade aprovada pelo [AvaliadorDeQualidade]. A perda de qualidade
/// pausa o prazo (veja [DesafioPausado] e o ADR 0003).
final class ProvaDeVida {
  ProvaDeVida({
    math.Random? random,
    DateTime Function()? relogio,
    this.tempoPorDesafio = const Duration(seconds: 8),
    this.tempoMaximoEmPausa = const Duration(seconds: 10),
    AvaliadorDeQualidade? qualidade,
  }) : _relogio = relogio ?? DateTime.now,
       _qualidade = qualidade ?? AvaliadorDeQualidade(),
       desafios = sortearDesafios(random ?? math.Random.secure());

  /// O tempo vale para cada desafio, não para a prova inteira: um desafio
  /// difícil (a piscada, por exemplo) não tira tempo dos outros.
  final Duration tempoPorDesafio;

  /// Soma máxima das pausas na prova inteira.
  ///
  /// A pausa congela o prazo, e sem um limite ela daria tempo sem fim. Esse
  /// tempo ajuda um ataque: a pessoa pausa (tampa a câmera, por exemplo),
  /// procura um trecho de vídeo com o movimento pedido e volta. 10 s dão
  /// para ajustar a posição algumas vezes e são pouco para preparar a
  /// resposta. O limite vale para a prova, e não por desafio, para não
  /// somar 30 s em 3 desafios.
  final Duration tempoMaximoEmPausa;

  /// A ordem sorteada. É pública para a tela e para os testes.
  final List<Desafio> desafios;

  final DateTime Function() _relogio;
  final AvaliadorDeQualidade _qualidade;

  EstadoProvaDeVida _estado = const AguardandoRosto();
  int _indice = 0;
  DateTime? _prazo;
  DetectorDeDesafio? _detector;

  /// O `idDeRastreio` do rosto que começou a prova.
  int? _idDoRosto;

  /// Início da pausa atual (`null` fora da pausa).
  DateTime? _pausadoDesde;

  /// O tempo do desafio na hora da pausa. Na volta, o prazo novo é
  /// "agora + este valor".
  Duration _restanteNaPausa = Duration.zero;

  /// Soma das pausas já terminadas.
  Duration _tempoEmPausa = Duration.zero;

  EstadoProvaDeVida get estado => _estado;

  /// Sorteia os 3 desafios: piscar, sorrir e virar a cabeça (com o lado
  /// sorteado), em ordem aleatória.
  ///
  /// Os 3 tipos aparecem sempre, só a ordem e o lado mudam. Assim a prova
  /// pede sempre os 3 sinais de vida (olhos, boca e movimento da cabeça), e
  /// uma gravação de vídeo não sabe a ordem antes.
  ///
  /// Em produção, o padrão é o `Random.secure()`: um gerador previsível
  /// permite prever a ordem.
  static List<Desafio> sortearDesafios(math.Random random) {
    final lado = random.nextBool() ? LadoCabeca.esquerda : LadoCabeca.direita;
    return [const Piscar(), const Sorrir(), VirarCabeca(lado)]..shuffle(random);
  }

  /// Processa um frame e devolve o novo estado.
  EstadoProvaDeVida processar(FrameDeRostos frame) {
    switch (_estado) {
      case Aprovado() || Reprovado():
        // Estado final: os frames que chegam depois não mudam o resultado.
        return _estado;
      case AguardandoRosto():
        return _estado = _aguardar(frame);
      case DesafioEmAndamento():
        return _estado = _avaliar(frame);
      case DesafioPausado():
        return _estado = _avaliarPausado(frame);
    }
  }

  /// Confere o prazo sem frame novo e atualiza o tempo restante. Chame num
  /// timer (por exemplo, a cada 250 ms).
  ///
  /// Na pausa, o prazo do desafio não corre, mas o limite de pausa corre.
  EstadoProvaDeVida verificarPrazo() {
    switch (_estado) {
      case DesafioEmAndamento():
        _estado = _prazoVencido()
            ? _reprovar(MotivoReprovacao.tempoEsgotado)
            : _emAndamento();
      case DesafioPausado(:final qualidade):
        _estado = _pausaEsgotada()
            ? _reprovar(MotivoReprovacao.qualidadeInsuficiente)
            : _pausado(qualidade);
      case AguardandoRosto() || Aprovado() || Reprovado():
        break;
    }
    return _estado;
  }

  /// Antes do início, nada reprova: a qualidade só diz o que corrigir. O
  /// frame com 2 pessoas também cai aqui, como um motivo de recusa.
  EstadoProvaDeVida _aguardar(FrameDeRostos frame) {
    switch (_qualidade.avaliar(frame)) {
      case QualidadeRecusada recusada:
        return AguardandoRosto(qualidade: recusada);
      case QualidadeAprovada():
        // A aprovação garante 1 rosto só no frame.
        _idDoRosto = frame.principal?.idDeRastreio;
        return _iniciarDesafio(0);
    }
  }

  /// A ordem das verificações importa:
  ///
  /// 1. **Prazo primeiro.** Um frame que chega depois do prazo não pode
  ///    concluir o desafio, mesmo se mostrar o movimento certo.
  /// 2. **Segurança depois** (mais de 1 rosto, rosto trocado). O frame
  ///    suspeito reprova antes de contar para o desafio: senão, outra pessoa
  ///    podia fazer o último movimento e aprovar a prova.
  /// 3. **Qualidade** (Fase 3). Ela vem depois da segurança: com 2 rostos, a
  ///    prova reprova, e não só pausa. Um frame ruim pausa o desafio e não
  ///    chega ao detector.
  /// 4. **Desafio por último.**
  EstadoProvaDeVida _avaliar(FrameDeRostos frame) {
    if (_prazoVencido()) return _reprovar(MotivoReprovacao.tempoEsgotado);

    if (_suspeito(frame) case final motivo?) return _reprovar(motivo);

    final qualidade = _avaliarQualidade(frame);
    // O frame sem rosto (a pessoa saiu do quadro ou a luz piorou) também
    // pausa, com o motivo `semRosto`. Se o rosto voltar, o ML Kit costuma dar
    // um ID novo, e a regra de troca de rosto reprova. É de propósito: sem o
    // rastreio contínuo, não dá para garantir que é a mesma pessoa.
    if (qualidade is QualidadeRecusada) return _pausar(qualidade);

    // Com a qualidade aprovada, o frame tem exatamente 1 rosto.
    if (!_detector!.processar(frame.principal!)) return _emAndamento();

    final proximo = _indice + 1;
    return proximo == desafios.length
        ? Aprovado(List.unmodifiable(desafios))
        : _iniciarDesafio(proximo);
  }

  /// Na pausa, a segurança vale do mesmo jeito: a troca de pessoa durante a
  /// pausa reprova. O desafio volta só depois de a qualidade ficar aprovada
  /// de novo (com os frames de estabilidade).
  EstadoProvaDeVida _avaliarPausado(FrameDeRostos frame) {
    if (_pausaEsgotada()) {
      return _reprovar(MotivoReprovacao.qualidadeInsuficiente);
    }

    if (_suspeito(frame) case final motivo?) return _reprovar(motivo);

    return switch (_avaliarQualidade(frame)) {
      QualidadeRecusada recusada => _pausado(recusada),
      QualidadeAprovada() => _retomar(),
    };
  }

  /// Mais de 1 rosto ou rosto trocado. Durante a prova, os 2 reprovam.
  MotivoReprovacao? _suspeito(FrameDeRostos frame) {
    if (frame.rostos.length > 1) return MotivoReprovacao.maisDeUmRosto;
    final rosto = frame.principal;
    if (rosto != null && _rostoTrocado(rosto)) {
      return MotivoReprovacao.rostoTrocado;
    }
    return null;
  }

  /// No desafio "vire a cabeça", o ângulo Y é o próprio movimento pedido, e
  /// o limite do Y fica desligado.
  ResultadoQualidade _avaliarQualidade(FrameDeRostos frame) => _qualidade
      .avaliar(frame, permitirGiroLateral: desafios[_indice] is VirarCabeca);

  /// Congela o tempo restante do desafio.
  DesafioPausado _pausar(QualidadeRecusada qualidade) {
    final agora = _relogio();
    final restante = _prazo!.difference(agora);
    _restanteNaPausa = restante.isNegative ? Duration.zero : restante;
    _pausadoDesde = agora;
    return _pausado(qualidade);
  }

  /// Volta ao desafio com o tempo que restava e com um detector **novo**.
  ///
  /// O detector novo descarta o progresso parcial (por exemplo, os olhos já
  /// fechados de uma piscada). Assim, o desafio precisa de uma sequência
  /// contínua de frames bons: não dá para juntar um pedaço antes da pausa
  /// com outro depois. O custo é pequeno: cada desafio leva menos de 1 s.
  EstadoProvaDeVida _retomar() {
    final agora = _relogio();
    _tempoEmPausa += agora.difference(_pausadoDesde!);
    _pausadoDesde = null;
    _prazo = agora.add(_restanteNaPausa);
    _detector = DetectorDeDesafio.para(desafios[_indice]);
    return _emAndamento();
  }

  Duration _pausaTotal() =>
      _tempoEmPausa + _relogio().difference(_pausadoDesde!);

  bool _pausaEsgotada() => _pausaTotal() >= tempoMaximoEmPausa;

  DesafioPausado _pausado(QualidadeRecusada qualidade) {
    final pausaRestante = tempoMaximoEmPausa - _pausaTotal();
    return DesafioPausado(
      desafio: desafios[_indice],
      numero: _indice + 1,
      total: desafios.length,
      tempoRestante: _restanteNaPausa,
      pausaRestante: pausaRestante.isNegative ? Duration.zero : pausaRestante,
      qualidade: qualidade,
    );
  }

  /// Compara o ID só quando os 2 lados têm ID.
  ///
  /// Armadilha do ML Kit: a documentação avisa que o rastreio com o contorno
  /// ligado (`CONTOUR_MODE_ALL`) pode não dar resultados úteis, e o
  /// `trackingId` pode vir `null`. Se o `null` reprovasse, a prova nunca
  /// passaria nesse caso. Confira no aparelho se o ID vem preenchido; se
  /// não vier, a proteção contra troca de rosto fica sem efeito.
  bool _rostoTrocado(Rosto rosto) {
    final inicial = _idDoRosto;
    final atual = rosto.idDeRastreio;
    if (inicial == null) {
      // O rosto inicial veio sem ID: o primeiro ID que aparecer vira a
      // referência.
      _idDoRosto = atual;
      return false;
    }
    return atual != null && atual != inicial;
  }

  EstadoProvaDeVida _iniciarDesafio(int indice) {
    _indice = indice;
    _prazo = _relogio().add(tempoPorDesafio);
    _detector = DetectorDeDesafio.para(desafios[indice]);
    return _emAndamento();
  }

  bool _prazoVencido() => !_relogio().isBefore(_prazo!);

  DesafioEmAndamento _emAndamento() {
    final restante = _prazo!.difference(_relogio());
    return DesafioEmAndamento(
      desafio: desafios[_indice],
      numero: _indice + 1,
      total: desafios.length,
      prazo: _prazo!,
      tempoRestante: restante.isNegative ? Duration.zero : restante,
    );
  }

  Reprovado _reprovar(MotivoReprovacao motivo) =>
      Reprovado(motivo, desafio: desafios[_indice]);
}
