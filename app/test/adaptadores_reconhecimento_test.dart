import 'dart:convert';

import 'package:flutter/foundation.dart';

import 'package:checkin_facial_app/src/infra/capturador_de_rosto_nativo.dart';
import 'package:checkin_facial_app/src/infra/gerador_de_embedding_tflite.dart';
import 'package:checkin_facial_app/src/infra/repositorio_de_cadastro_seguro.dart';
import 'package:checkin_facial_core/checkin_facial_core.dart';
import 'package:checkin_facial_native/checkin_facial_native.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

/// Bundle de assets com só os arquivos dados.
class _Bundle extends CachingAssetBundle {
  _Bundle(this.arquivos);

  final Map<String, Uint8List> arquivos;

  @override
  Future<ByteData> load(String key) async {
    final bytes = arquivos[key];
    if (bytes == null) throw FlutterError('Unable to load asset: "$key".');
    return ByteData.sublistView(bytes);
  }
}

void main() {
  group('CapturadorDeRostoNativo.converter', () {
    FrameDeRostosMsg frameMsg() => FrameDeRostosMsg(
      larguraBruta: 1280,
      alturaBruta: 960,
      rotacaoGraus: 270,
      lenteFrontal: true,
      rostos: [],
      timestampMs: 0,
      luminanciaMedia: 110,
    );

    test('converte o frame e o recorte RGB', () {
      final captura = CapturadorDeRostoNativo.converter(
        CapturaDeRostoMsg(
          frame: frameMsg(),
          rgb: Uint8List(4 * 4 * 3),
          tamanho: 4,
        ),
      );

      expect(captura.frame.rotacao, RotacaoDaImagem.graus270);
      expect(captura.frame.larguraEmPe, 960);
      expect(captura.recorte!.tamanho, 4);
    });

    test('sem os olhos, o recorte fica nulo', () {
      final captura = CapturadorDeRostoNativo.converter(
        CapturaDeRostoMsg(frame: frameMsg(), tamanho: 112),
      );

      expect(captura.recorte, isNull);
    });

    test('bytes a menos viram FalhaNaCaptura, e não um rosto', () {
      expect(
        () => CapturadorDeRostoNativo.converter(
          CapturaDeRostoMsg(frame: frameMsg(), rgb: Uint8List(10), tamanho: 4),
        ),
        throwsA(
          isA<FalhaNaCaptura>().having(
            (f) => f.codigo,
            'código',
            'recorte-invalido',
          ),
        ),
      );
    });
  });

  group('RepositorioDeCadastroSeguro', () {
    setUp(() => FlutterSecureStorage.setMockInitialValues({}));

    test('grava só o JSON do vetor, lê e exclui', () async {
      final repositorio = RepositorioDeCadastroSeguro();
      expect(await repositorio.ler(), isNull);

      await repositorio.salvar(
        Cadastro(
          embedding: Embedding([3, 4]),
          amostras: 3,
          idDoModelo: 'm',
          criadoEm: DateTime.utc(2026, 11, 30),
          consentimentoEm: DateTime.utc(2026, 11, 30),
        ),
      );
      final bruto = await const FlutterSecureStorage().read(
        key: RepositorioDeCadastroSeguro.chave,
      );
      expect((jsonDecode(bruto!) as Map).keys, isNot(contains('imagem')));

      final lido = (await repositorio.ler())!;
      expect(lido.embedding.valores, [
        closeTo(0.6, 1e-12),
        closeTo(0.8, 1e-12),
      ]);

      await repositorio.excluir();
      expect(await repositorio.ler(), isNull);
    });

    test('um valor que não é JSON vira CadastroIlegivel', () async {
      FlutterSecureStorage.setMockInitialValues({
        RepositorioDeCadastroSeguro.chave: 'isto não é json',
      });

      expect(
        RepositorioDeCadastroSeguro().ler(),
        throwsA(isA<CadastroIlegivel>()),
      );
    });
  });

  group('GeradorDeEmbeddingTflite.carregar', () {
    test('sem o arquivo, devolve ModeloAusente e não quebra', () async {
      final disponibilidade = await GeradorDeEmbeddingTflite.carregar(
        bundle: _Bundle({}),
      );

      expect(
        disponibilidade,
        isA<ModeloAusente>().having(
          (m) => m.caminho,
          'caminho',
          GeradorDeEmbeddingTflite.caminhoPadrao,
        ),
      );
    });

    test('um arquivo vazio também conta como ausente', () async {
      final disponibilidade = await GeradorDeEmbeddingTflite.carregar(
        bundle: _Bundle({GeradorDeEmbeddingTflite.caminhoPadrao: Uint8List(0)}),
      );

      expect(disponibilidade, isA<ModeloAusente>());
    });
  });
}
