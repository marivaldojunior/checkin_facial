import 'cadastro.dart';
import 'embedding.dart';

/// Resultado da comparação 1:1. É uma `sealed class`: a tela trata os 3
/// casos com um `switch` exaustivo.
sealed class ResultadoDaComparacao {
  const ResultadoDaComparacao();
}

/// A similaridade ficou no limiar ou acima dele.
final class MesmaPessoa extends ResultadoDaComparacao {
  const MesmaPessoa({required this.similaridade, required this.limiar});

  final double similaridade;
  final double limiar;

  double get distancia => 1 - similaridade;
}

/// A similaridade ficou abaixo do limiar.
final class OutraPessoa extends ResultadoDaComparacao {
  const OutraPessoa({required this.similaridade, required this.limiar});

  final double similaridade;
  final double limiar;

  double get distancia => 1 - similaridade;
}

/// Não deu para comparar. Não é "outra pessoa": a tela precisa dizer o
/// motivo, e não acusar a pessoa de não ser ela.
final class ComparacaoIndisponivel extends ResultadoDaComparacao {
  const ComparacaoIndisponivel(this.motivo);

  final MotivoDaIndisponibilidade motivo;
}

enum MotivoDaIndisponibilidade {
  semCadastro('Não existe um rosto cadastrado.'),
  cadastroIlegivel('O cadastro gravado não pode ser lido. Cadastre de novo.'),
  modeloAusente('O modelo de reconhecimento não está no app.'),
  // O vetor de um modelo não tem relação com o de outro, mesmo com o mesmo
  // tamanho. Comparar daria um número sem sentido.
  modeloDiferente('O cadastro foi feito com outro modelo. Cadastre de novo.'),
  falhaNoModelo('O modelo falhou ao processar o rosto.');

  const MotivoDaIndisponibilidade(this.mensagem);

  final String mensagem;
}

/// Compara o rosto do check-in com o cadastro, pela similaridade de
/// cosseno.
final class ComparadorDeRostos {
  const ComparadorDeRostos({this.limiar = limiarPadrao})
    : assert(limiar >= -1 && limiar <= 1, 'o limiar fica entre -1 e 1');

  /// Ponto de partida: similaridade de cosseno **0,5** (distância de cosseno
  /// 0,5, ou distância euclidiana 1,0 nos vetores normalizados).
  ///
  /// Por que 0,5:
  ///
  /// - Com os modelos de perda angular (ArcFace, MobileFaceNet), os pares de
  ///   pessoas diferentes ficam perto de 0 (vetores quase ortogonais), e os
  ///   pares da mesma pessoa ficam bem acima. 0,5 fica no meio da faixa.
  /// - Muitas implementações abertas do MobileFaceNet usam a distância
  ///   euclidiana perto de 1,0 nos vetores normalizados: é o mesmo número.
  ///
  /// **Este valor não vem de um artigo.** Ele depende do modelo, do
  /// recorte, da câmera e da luz. Calibre com as suas fotos (veja o ADR
  /// 0005): meça a similaridade de pares da mesma pessoa e de pessoas
  /// diferentes, e escolha o limiar pelo erro que você aceita.
  ///
  /// Trade-off: um limiar mais alto recusa mais impostores (menos falso
  /// aceite, o erro grave num check-in) e recusa mais vezes a pessoa certa
  /// (mais falsa rejeição, o erro chato).
  static const limiarPadrao = 0.5;

  final double limiar;

  ResultadoDaComparacao comparar(
    Embedding atual,
    Cadastro? cadastro, {
    required String idDoModelo,
  }) {
    if (cadastro == null) {
      return const ComparacaoIndisponivel(
        MotivoDaIndisponibilidade.semCadastro,
      );
    }
    if (cadastro.idDoModelo != idDoModelo ||
        cadastro.embedding.dimensao != atual.dimensao) {
      return const ComparacaoIndisponivel(
        MotivoDaIndisponibilidade.modeloDiferente,
      );
    }
    final similaridade = similaridadeCosseno(
      atual.valores,
      cadastro.embedding.valores,
    );
    // "No limiar" conta como a mesma pessoa: a regra fica igual à da
    // calibração ("aceita se s >= limiar").
    return similaridade >= limiar
        ? MesmaPessoa(similaridade: similaridade, limiar: limiar)
        : OutraPessoa(similaridade: similaridade, limiar: limiar);
  }
}
