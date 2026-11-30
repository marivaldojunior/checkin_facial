import 'dart:async';
import 'dart:isolate';

import 'package:checkin_facial_core/checkin_facial_core.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:tflite_flutter/tflite_flutter.dart';

/// Gera o embedding com o `tflite_flutter`, num **isolate de vida longa**.
///
/// ## Por que um isolate
///
/// A inferência do MobileFaceNet na CPU leva dezenas de milissegundos, e o
/// `Interpreter.invoke` é uma chamada FFI **síncrona**. Na thread da UI, ela
/// trava o preview e as animações durante esse tempo. O isolate tem a sua
/// própria thread: a UI continua a 60 quadros por segundo.
///
/// ## Isolate de vida longa, e não `Isolate.run`
///
/// | Opção | Problema |
/// | --- | --- |
/// | `Isolate.run` a cada embedding | Cada chamada abre o modelo de novo (lê o arquivo, monta o grafo, aloca os tensores). Isso custa mais que a própria inferência, e o cadastro faz 3 seguidas. |
/// | `Isolate.run` com `Interpreter.fromAddress` | O interpretador nasce na UI (a criação é síncrona e trava) e passa por endereço. O objeto nativo fica sem dono claro entre os isolates, e 2 chamadas ao mesmo tempo corrompem os tensores. |
/// | `IsolateInterpreter` do `tflite_flutter` | Também pede o `Interpreter` criado na UI. O preparo da entrada continua na UI. |
/// | **Isolate de vida longa (escolhido)** | Mais código (portas e protocolo). O modelo fica na memória enquanto a tela está aberta. |
///
/// No isolate escolhido, o modelo abre **uma vez**, fora da UI, e cada
/// pedido só copia 37 KB (o recorte 112x112 RGB). O provider do app fecha o
/// isolate ao sair da tela (`autoDispose`), e a memória volta.
///
/// ## Compatibilidade (conferida na Fase 4)
///
/// O `tflite_flutter` 0.12.1 usa o LiteRT 1.4.0 (bibliotecas com páginas de
/// 16 KB). Com o AGP 9 e o `android.builtInKotlin=false`, o build quebrou
/// por 2 motivos, corrigidos em `app/android/build.gradle.kts`: o alvo da
/// JVM do Kotlin (25) diferente do Java (11), e o cache incremental do
/// Kotlin com o código no `C:` e o build no `D:`. Veja o ADR 0005.
final class GeradorDeEmbeddingTflite implements GeradorDeEmbedding {
  GeradorDeEmbeddingTflite._({
    required this.tamanhoDeEntrada,
    required this.dimensao,
    required this.idDoModelo,
    required this.gabarito,
    required this._pedidos,
    required this._respostas,
    required this._erros,
    required this._pendentes,
  });

  /// O nome do arquivo que o app espera. Veja `assets/modelos/README.md`.
  static const caminhoPadrao = 'assets/modelos/mobilefacenet.tflite';

  @override
  final int tamanhoDeEntrada;

  @override
  final int dimensao;

  @override
  final String idDoModelo;

  @override
  final GabaritoDosOlhos gabarito;

  final SendPort _pedidos;
  final ReceivePort _respostas;
  final ReceivePort _erros;
  final Map<int, Completer<Embedding>> _pendentes;
  var _proximoId = 0;
  var _fechado = false;

  /// Abre o modelo e devolve a situação dele. Nunca lança: sem o arquivo, o
  /// app mostra "modelo ausente" e continua a funcionar.
  ///
  /// [normalizacao] e [gabarito] dependem do modelo. Os padrões servem para
  /// o MobileFaceNet com o alinhamento do InsightFace.
  static Future<DisponibilidadeDoModelo> carregar({
    AssetBundle? bundle,
    String caminho = caminhoPadrao,
    NormalizacaoDePixels normalizacao = const NormalizacaoDePixels(),
    GabaritoDosOlhos gabarito = GabaritoDosOlhos.arcFace,
    int threads = 2,
  }) async {
    final ByteData dados;
    try {
      dados = await (bundle ?? rootBundle).load(caminho);
    } on FlutterError {
      // O `PlatformAssetBundle` lança `FlutterError` ("Unable to load
      // asset") quando o arquivo não está no pacote.
      return ModeloAusente(caminho);
    }
    if (dados.lengthInBytes == 0) return ModeloAusente(caminho);

    final respostas = ReceivePort('embedding.respostas');
    final erros = ReceivePort('embedding.erros');
    final pronto = Completer<Object>();
    final pendentes = <int, Completer<Embedding>>{};
    GeradorDeEmbeddingTflite? gerador;

    // Um ouvinte só para a porta inteira: a 1ª mensagem diz se o modelo
    // abriu, e as outras respondem os pedidos.
    respostas.listen((mensagem) {
      switch (mensagem) {
        case _Pronto() || _FalhaAoCarregar():
          if (!pronto.isCompleted) pronto.complete(mensagem);
        case _Resposta(:final id, :final valores):
          pendentes.remove(id)?.complete(Embedding(valores));
        case _Erro(:final id, :final detalhe):
          pendentes.remove(id)?.completeError(StateError(detalhe));
      }
    });
    // Um erro não tratado no isolate (um `SIGSEGV` do código nativo não
    // chega aqui: ele derruba o app inteiro).
    erros.listen((erro) {
      final detalhe = '$erro';
      if (!pronto.isCompleted) pronto.complete(_FalhaAoCarregar(detalhe));
      gerador?._falharPendentes(detalhe);
    });

    final Isolate isolate;
    try {
      isolate = await Isolate.spawn(
        _principalDoTrabalhador,
        _Inicio(
          respostas: respostas.sendPort,
          // O `TransferableTypedData` passa o modelo (alguns MB) sem uma
          // segunda cópia na fila de mensagens.
          modelo: TransferableTypedData.fromList([
            dados.buffer.asUint8List(dados.offsetInBytes, dados.lengthInBytes),
          ]),
          normalizacao: normalizacao,
          threads: threads,
        ),
        onError: erros.sendPort,
        errorsAreFatal: false,
        debugName: 'gerador-de-embedding',
      );
    } on Object catch (erro) {
      respostas.close();
      erros.close();
      return ModeloInvalido('não foi possível iniciar o isolate: $erro');
    }

    switch (await pronto.future) {
      case _Pronto(:final pedidos, :final tamanho, :final dimensao, :final id):
        return ModeloPronto(
          gerador = GeradorDeEmbeddingTflite._(
            tamanhoDeEntrada: tamanho,
            dimensao: dimensao,
            idDoModelo: id,
            gabarito: gabarito,
            pedidos: pedidos,
            respostas: respostas,
            erros: erros,
            pendentes: pendentes,
          ),
        );
      case final _FalhaAoCarregar falha:
        isolate.kill(priority: Isolate.immediate);
        respostas.close();
        erros.close();
        return ModeloInvalido(falha.detalhe);
      case final outra:
        throw StateError('mensagem inesperada do isolate: $outra');
    }
  }

  @override
  Future<Embedding> gerar(RostoRecortado rosto) {
    if (_fechado) {
      return Future.error(StateError('o gerador de embedding foi fechado'));
    }
    if (rosto.tamanho != tamanhoDeEntrada) {
      return Future.error(
        ArgumentError(
          'o modelo espera $tamanhoDeEntrada px, recebeu ${rosto.tamanho}',
        ),
      );
    }
    final id = _proximoId++;
    final completer = Completer<Embedding>();
    _pendentes[id] = completer;
    _pedidos.send(_Pedido(id, TransferableTypedData.fromList([rosto.rgb])));
    return completer.future;
  }

  @override
  Future<void> fechar() async {
    if (_fechado) return;
    _fechado = true;
    // O isolate fecha o interpretador e sai sozinho quando a porta dele
    // fecha. Armadilha: um `Isolate.kill` aqui mataria o isolate antes de
    // ele ler o `_Fechar`. A memória nativa do TFLite (o modelo e os
    // tensores) não tem finalizador e vazaria a cada visita à tela.
    _pedidos.send(const _Fechar());
    _falharPendentes('o gerador de embedding foi fechado');
    _respostas.close();
    _erros.close();
  }

  void _falharPendentes(String detalhe) {
    for (final completer in _pendentes.values) {
      completer.completeError(StateError(detalhe));
    }
    _pendentes.clear();
  }
}

// ---------------------------------------------------------------------------
// Protocolo entre a UI e o isolate. As classes passam por `SendPort.send`:
// o isolate nasce com `Isolate.spawn` do mesmo código, então ele aceita
// objetos Dart comuns, e não só tipos primitivos.
// ---------------------------------------------------------------------------

final class _Inicio {
  const _Inicio({
    required this.respostas,
    required this.modelo,
    required this.normalizacao,
    required this.threads,
  });

  final SendPort respostas;
  final TransferableTypedData modelo;
  final NormalizacaoDePixels normalizacao;
  final int threads;
}

final class _Pronto {
  const _Pronto(this.pedidos, this.tamanho, this.dimensao, this.id);

  final SendPort pedidos;
  final int tamanho;
  final int dimensao;
  final String id;
}

final class _FalhaAoCarregar {
  const _FalhaAoCarregar(this.detalhe);

  final String detalhe;
}

final class _Pedido {
  const _Pedido(this.id, this.rgb);

  final int id;
  final TransferableTypedData rgb;
}

final class _Resposta {
  const _Resposta(this.id, this.valores);

  final int id;
  final Float32List valores;
}

final class _Erro {
  const _Erro(this.id, this.detalhe);

  final int id;
  final String detalhe;
}

final class _Fechar {
  const _Fechar();
}

/// O código que roda dentro do isolate.
void _principalDoTrabalhador(_Inicio inicio) {
  final pedidos = ReceivePort('embedding.pedidos');
  final Interpreter interpretador;
  final int tamanho;
  try {
    final bytes = inicio.modelo.materialize().asUint8List();
    // 2 threads: o MobileFaceNet é pequeno, e mais threads disputam a CPU
    // com a câmera e o ML Kit, que continuam a rodar durante a captura.
    interpretador = Interpreter.fromBuffer(
      bytes,
      options: InterpreterOptions()..threads = inicio.threads,
    );
    final entrada = interpretador.getInputTensor(0);
    final saida = interpretador.getOutputTensor(0);
    final problema = _problemaNoFormato(entrada, saida);
    if (problema != null) {
      interpretador.close();
      pedidos.close();
      inicio.respostas.send(_FalhaAoCarregar(problema));
      return;
    }
    tamanho = entrada.shape[1];
    inicio.respostas.send(
      _Pronto(pedidos.sendPort, tamanho, saida.shape[1], _impressao(bytes)),
    );
  } on Object catch (erro) {
    // Arquivo que não é um modelo, ou a biblioteca nativa ausente (os
    // testes no Windows caem aqui).
    pedidos.close();
    inicio.respostas.send(_FalhaAoCarregar('$erro'));
    return;
  }

  pedidos.listen((mensagem) {
    switch (mensagem) {
      case _Pedido(:final id, :final rgb):
        try {
          final rosto = RostoRecortado(
            rgb: rgb.materialize().asUint8List(),
            tamanho: tamanho,
          );
          final entrada = prepararEntrada(rosto, inicio.normalizacao);
          // `data =` copia os bytes direto no tensor, sem a conversão de
          // listas aninhadas do `run` (mais lenta e com mais alocação).
          interpretador.getInputTensor(0).data = entrada.buffer.asUint8List();
          interpretador.invoke();
          // `data` é uma visão da memória nativa: a cópia (`fromList`) é
          // obrigatória antes do próximo `invoke`. Ela também alinha os
          // bytes para a visão `Float32List`.
          final bytes = Uint8List.fromList(
            interpretador.getOutputTensor(0).data,
          );
          inicio.respostas.send(_Resposta(id, bytes.buffer.asFloat32List()));
        } on Object catch (erro) {
          inicio.respostas.send(_Erro(id, '$erro'));
        }
      case _Fechar():
        interpretador.close();
        pedidos.close();
    }
  });
}

/// O app só sabe usar a entrada `float32 [1, N, N, 3]` (NHWC) e a saída
/// `float32 [1, D]`. Um modelo quantizado (`uint8`/`int8`) pede outra
/// conversão da entrada e da saída.
String? _problemaNoFormato(Tensor entrada, Tensor saida) {
  final e = entrada.shape;
  if (e.length != 4 || e[0] != 1 || e[1] != e[2] || e[3] != 3) {
    return 'entrada $e; o app espera [1, N, N, 3]';
  }
  if (entrada.type != TensorType.float32) {
    return 'entrada ${entrada.type}; o app espera float32';
  }
  final s = saida.shape;
  if (s.length != 2 || s[0] != 1 || s[1] < 1) {
    return 'saída $s; o app espera [1, D]';
  }
  if (saida.type != TensorType.float32) {
    return 'saída ${saida.type}; o app espera float32';
  }
  return null;
}

/// Identifica o arquivo do modelo (tamanho + FNV-1a de 32 bits). Não é
/// criptográfico: só serve para perceber que o modelo mudou entre o
/// cadastro e o check-in. Um SHA-256 pediria o pacote `crypto` sem ganho.
String _impressao(Uint8List bytes) {
  var hash = 0x811c9dc5;
  for (final byte in bytes) {
    hash = ((hash ^ byte) * 0x01000193) & 0xFFFFFFFF;
  }
  return 'tflite-${bytes.length}-${hash.toRadixString(16).padLeft(8, '0')}';
}
