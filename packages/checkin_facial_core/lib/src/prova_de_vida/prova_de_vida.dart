import 'dart:math' as math;

import '../biometria/biometria.dart';
import '../deteccao/rosto.dart';
import 'detector_de_desafio.dart';

/// Motivo da reprovação, com o texto para a tela.
enum MotivoReprovacao {
  tempoEsgotado('O tempo do desafio acabou.'),
  rostoTrocado('O rosto mudou no meio da prova.'),
  maisDeUmRosto('Apareceu mais de um rosto na câmera.');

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
final class AguardandoRosto extends EstadoProvaDeVida {
  const AguardandoRosto({this.maisDeUmRosto = false});

  /// `true` quando o último frame tinha mais de 1 rosto. Antes do início isso
  /// não reprova, só pede para ficar uma pessoa na frente da câmera.
  final bool maisDeUmRosto;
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
final class ProvaDeVida {
  ProvaDeVida({
    math.Random? random,
    DateTime Function()? relogio,
    this.tempoPorDesafio = const Duration(seconds: 8),
  }) : _relogio = relogio ?? DateTime.now,
       desafios = sortearDesafios(random ?? math.Random.secure());

  /// O tempo vale para cada desafio, não para a prova inteira: um desafio
  /// difícil (a piscada, por exemplo) não tira tempo dos outros.
  final Duration tempoPorDesafio;

  /// A ordem sorteada. É pública para a tela e para os testes.
  final List<Desafio> desafios;

  final DateTime Function() _relogio;

  EstadoProvaDeVida _estado = const AguardandoRosto();
  int _indice = 0;
  DateTime? _prazo;
  DetectorDeDesafio? _detector;

  /// O `idDeRastreio` do rosto que começou a prova.
  int? _idDoRosto;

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
    }
  }

  /// Confere o prazo sem frame novo e atualiza o tempo restante. Chame num
  /// timer (por exemplo, a cada 250 ms).
  EstadoProvaDeVida verificarPrazo() {
    if (_estado case DesafioEmAndamento()) {
      _estado = _prazoVencido()
          ? _reprovar(MotivoReprovacao.tempoEsgotado)
          : _emAndamento();
    }
    return _estado;
  }

  EstadoProvaDeVida _aguardar(FrameDeRostos frame) {
    if (frame.rostos.length > 1) {
      return const AguardandoRosto(maisDeUmRosto: true);
    }
    final rosto = frame.principal;
    if (rosto == null) return const AguardandoRosto();

    _idDoRosto = rosto.idDeRastreio;
    return _iniciarDesafio(0);
  }

  /// A ordem das verificações importa:
  ///
  /// 1. **Prazo primeiro.** Um frame que chega depois do prazo não pode
  ///    concluir o desafio, mesmo se mostrar o movimento certo.
  /// 2. **Segurança depois** (mais de 1 rosto, rosto trocado). O frame
  ///    suspeito reprova antes de contar para o desafio: senão, outra pessoa
  ///    podia fazer o último movimento e aprovar a prova.
  /// 3. **Desafio por último.**
  EstadoProvaDeVida _avaliar(FrameDeRostos frame) {
    if (_prazoVencido()) return _reprovar(MotivoReprovacao.tempoEsgotado);

    if (frame.rostos.length > 1) {
      return _reprovar(MotivoReprovacao.maisDeUmRosto);
    }

    final rosto = frame.principal;
    // Frame sem rosto (a pessoa saiu do quadro ou a luz piorou): o desafio
    // continua e o prazo continua a correr. Se o rosto voltar, o ML Kit
    // costuma dar um ID novo, e a regra abaixo reprova. É de propósito: sem
    // o rastreio contínuo, não dá para garantir que é a mesma pessoa.
    if (rosto == null) return _emAndamento();

    if (_rostoTrocado(rosto)) return _reprovar(MotivoReprovacao.rostoTrocado);

    if (!_detector!.processar(rosto)) return _emAndamento();

    final proximo = _indice + 1;
    return proximo == desafios.length
        ? Aprovado(List.unmodifiable(desafios))
        : _iniciarDesafio(proximo);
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
