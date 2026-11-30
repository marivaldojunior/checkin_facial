import 'dart:typed_data';

import 'package:checkin_facial_core/checkin_facial_core.dart';
import 'package:test/test.dart';

/// Recorte 112x112 em que cada bloco de bytes tem um nível fixo. Com o
/// gerador fake de 8 dimensões, cada nível vira 1 valor do embedding.
RostoRecortado recorteDe(List<int> niveis, {int tamanho = 112}) {
  final total = tamanho * tamanho * 3;
  final porBloco = total ~/ niveis.length;
  return RostoRecortado(
    rgb: Uint8List.fromList([
      for (var i = 0; i < total; i++)
        niveis[(i ~/ porBloco).clamp(0, niveis.length - 1)],
    ]),
    tamanho: tamanho,
  );
}

const pessoaA = [200, 50, 180, 60, 220, 40, 170, 90];
const pessoaAComRuido = [205, 47, 176, 66, 214, 45, 168, 95];
const pessoaB = [50, 200, 60, 180, 40, 220, 90, 170];

void main() {
  final criadoEm = DateTime.utc(2026, 11, 30, 9);
  final consentimentoEm = DateTime.utc(2026, 11, 30, 8, 59);

  group('Embedding e normalização L2', () {
    test('normalizado tem norma 1 e mantém a direção', () {
      final e = Embedding([3, 4]).normalizado();

      expect(e.norma, closeTo(1, 1e-12));
      expect(e.valores, [closeTo(0.6, 1e-12), closeTo(0.8, 1e-12)]);
    });

    test('recusa o vetor vazio e o vetor nulo', () {
      expect(() => Embedding(const []), throwsArgumentError);
      expect(() => Embedding([0, 0]).normalizado(), throwsArgumentError);
    });

    test('a similaridade de vetores normalizados é o produto escalar', () {
      final a = Embedding([1, 2, 2]).normalizado().valores;
      final b = Embedding([2, 1, 2]).normalizado().valores;
      final produto = a[0] * b[0] + a[1] * b[1] + a[2] * b[2];

      expect(similaridadeCosseno(a, b), closeTo(produto, 1e-12));
      expect(produto, closeTo(8 / 9, 1e-12));
    });

    test('a distância euclidiana² é 2 - 2s nos vetores normalizados', () {
      final a = Embedding([1, 0]).normalizado().valores;
      final b = Embedding([1, 1]).normalizado().valores;
      final s = similaridadeCosseno(a, b);
      final d2 = (a[0] - b[0]) * (a[0] - b[0]) + (a[1] - b[1]) * (a[1] - b[1]);

      expect(d2, closeTo(2 - 2 * s, 1e-12));
    });
  });

  group('Cadastro', () {
    test('a média usa as amostras normalizadas, com o mesmo peso', () {
      // A segunda amostra tem norma 10 vezes maior. Sem normalizar antes,
      // ela puxaria a média.
      final cadastro = Cadastro.dasAmostras(
        [
          Embedding([1, 0]),
          Embedding([0, 10]),
        ],
        idDoModelo: 'm',
        criadoEm: criadoEm,
        consentimentoEm: consentimentoEm,
      );

      expect(cadastro.amostras, 2);
      expect(cadastro.embedding.norma, closeTo(1, 1e-12));
      expect(
        cadastro.embedding.valores[0],
        closeTo(cadastro.embedding.valores[1], 1e-12),
      );
    });

    test('recusa amostras vazias ou de tamanhos diferentes', () {
      Cadastro criar(List<Embedding> amostras) => Cadastro.dasAmostras(
        amostras,
        idDoModelo: 'm',
        criadoEm: criadoEm,
        consentimentoEm: consentimentoEm,
      );

      expect(() => criar(const []), throwsArgumentError);
      expect(
        () => criar([
          Embedding([1, 0]),
          Embedding([1, 0, 0]),
        ]),
        throwsArgumentError,
      );
    });

    test('a consistência é a menor similaridade entre 2 amostras', () {
      final amostras = [
        Embedding([1, 0]),
        Embedding([1, 0.1]),
        Embedding([0, 1]),
      ];

      expect(Cadastro.consistencia(amostras), closeTo(0, 1e-12));
      expect(
        Cadastro.consistencia(amostras.take(2).toList()),
        greaterThan(0.99),
      );
    });

    test('o JSON guarda só o vetor, o modelo e as datas', () {
      final cadastro = Cadastro.dasAmostras(
        [
          Embedding([0.2, 0.4, 0.4]),
        ],
        idDoModelo: 'modelo-x',
        criadoEm: criadoEm,
        consentimentoEm: consentimentoEm,
      );

      final json = cadastro.paraJson();
      expect(json.keys, {
        'versao',
        'modelo',
        'amostras',
        'criadoEm',
        'consentimentoEm',
        'embedding',
      });

      final lido = Cadastro.deJson(json);
      expect(lido.idDoModelo, 'modelo-x');
      expect(lido.amostras, 1);
      expect(lido.criadoEm, criadoEm);
      expect(lido.consentimentoEm, consentimentoEm);
      expect(lido.embedding.valores, cadastro.embedding.valores);
    });

    test('um JSON quebrado ou de outra versão vira CadastroIlegivel', () {
      final bom = Cadastro.dasAmostras(
        [
          Embedding([1, 1]),
        ],
        idDoModelo: 'm',
        criadoEm: criadoEm,
        consentimentoEm: consentimentoEm,
      ).paraJson();

      expect(
        () => Cadastro.deJson({...bom, 'versao': 99}),
        throwsA(isA<CadastroIlegivel>()),
      );
      expect(
        () => Cadastro.deJson({...bom, 'embedding': 'x'}),
        throwsA(isA<CadastroIlegivel>()),
      );
      expect(
        () => Cadastro.deJson({...bom}..remove('modelo')),
        throwsA(isA<CadastroIlegivel>()),
      );
    });

    test('o repositório fake grava, lê e exclui', () async {
      final repositorio = RepositorioDeCadastroFake();
      expect(await repositorio.ler(), isNull);

      await repositorio.salvar(
        Cadastro.dasAmostras(
          [
            Embedding([1, 2]),
          ],
          idDoModelo: 'm',
          criadoEm: criadoEm,
          consentimentoEm: consentimentoEm,
        ),
      );
      expect((await repositorio.ler())!.idDoModelo, 'm');

      await repositorio.excluir();
      expect(await repositorio.ler(), isNull);
    });
  });

  group('ComparadorDeRostos', () {
    Cadastro cadastroDe(List<double> v, {String modelo = 'm'}) => Cadastro(
      embedding: Embedding(v),
      amostras: 1,
      idDoModelo: modelo,
      criadoEm: criadoEm,
      consentimentoEm: consentimentoEm,
    );

    test('o padrão é 0,5', () {
      expect(const ComparadorDeRostos().limiar, 0.5);
    });

    test('acima ou no limiar é a mesma pessoa; abaixo, outra pessoa', () {
      const comparador = ComparadorDeRostos(limiar: 0.6);
      final cadastro = cadastroDe([1, 0]);

      // cos(45°) = 0,707; cos(60°) = 0,5.
      expect(
        comparador.comparar(Embedding([1, 1]), cadastro, idDoModelo: 'm'),
        isA<MesmaPessoa>()
            .having(
              (r) => r.similaridade,
              'similaridade',
              closeTo(0.7071, 1e-4),
            )
            .having((r) => r.distancia, 'distância', closeTo(0.2929, 1e-4)),
      );
      expect(
        comparador.comparar(
          Embedding([0.5, 0.8660254]),
          cadastro,
          idDoModelo: 'm',
        ),
        isA<OutraPessoa>().having((r) => r.limiar, 'limiar', 0.6),
      );
    });

    test('a similaridade igual ao limiar conta como a mesma pessoa', () {
      const comparador = ComparadorDeRostos(limiar: 1);
      final cadastro = cadastroDe([2, 0]);

      expect(
        comparador.comparar(Embedding([1, 0]), cadastro, idDoModelo: 'm'),
        isA<MesmaPessoa>(),
      );
    });

    test(
      'sem cadastro ou com outro modelo, a comparação fica indisponível',
      () {
        const comparador = ComparadorDeRostos();

        expect(
          comparador.comparar(Embedding([1, 0]), null, idDoModelo: 'm'),
          isA<ComparacaoIndisponivel>().having(
            (r) => r.motivo,
            'motivo',
            MotivoDaIndisponibilidade.semCadastro,
          ),
        );
        expect(
          comparador.comparar(
            Embedding([1, 0]),
            cadastroDe([1, 0], modelo: 'outro'),
            idDoModelo: 'm',
          ),
          isA<ComparacaoIndisponivel>().having(
            (r) => r.motivo,
            'motivo',
            MotivoDaIndisponibilidade.modeloDiferente,
          ),
        );
        expect(
          comparador.comparar(
            Embedding([1, 0, 0]),
            cadastroDe([1, 0]),
            idDoModelo: 'm',
          ),
          isA<ComparacaoIndisponivel>(),
        );
      },
    );
  });

  group('captura e entrada do modelo', () {
    test('o gabarito ArcFace põe os olhos nas posições do InsightFace', () {
      const g = GabaritoDosOlhos.arcFace;

      expect(g.xOlhoDireitoDaPessoa * 112, closeTo(38.2946, 1e-9));
      expect(g.xOlhoEsquerdoDaPessoa * 112, closeTo(73.5318, 1e-9));
      expect(g.yDosOlhos * 112, closeTo(51.59885, 1e-9));
    });

    test('o recorte confere o número de bytes', () {
      expect(
        () => RostoRecortado(rgb: Uint8List(10), tamanho: 112),
        throwsArgumentError,
      );
      expect(RostoRecortado(rgb: Uint8List(2 * 2 * 3), tamanho: 2).tamanho, 2);
    });

    test('prepararEntrada aplica (pixel - 127,5) / 128 em RGB', () {
      final rosto = RostoRecortado(
        rgb: Uint8List.fromList([0, 128, 255]),
        tamanho: 1,
      );

      expect(prepararEntrada(rosto), [
        closeTo(-127.5 / 128, 1e-6),
        closeTo(0.5 / 128, 1e-6),
        closeTo(127.5 / 128, 1e-6),
      ]);
    });

    test('prepararEntrada troca os canais com bgr', () {
      final rosto = RostoRecortado(
        rgb: Uint8List.fromList([255, 128, 0]),
        tamanho: 1,
      );

      final entrada = prepararEntrada(
        rosto,
        const NormalizacaoDePixels(media: 0, divisor: 1, bgr: true),
      );
      expect(entrada, [0, 128, 255]);
    });

    test('o gerador fake é determinístico e separa as pessoas', () async {
      final gerador = GeradorDeEmbeddingFake();

      final a1 = await gerador.gerar(recorteDe(pessoaA));
      final a2 = await gerador.gerar(recorteDe(pessoaA));
      final aRuido = await gerador.gerar(recorteDe(pessoaAComRuido));
      final b = await gerador.gerar(recorteDe(pessoaB));

      expect(a1.valores, a2.valores);
      expect(a1.dimensao, 8);
      expect(
        similaridadeCosseno(a1.valores, aRuido.valores),
        greaterThan(0.99),
      );
      expect(similaridadeCosseno(a1.valores, b.valores), lessThan(0));
      expect(gerador.chamadas, 4);
    });

    test('o gerador fake recusa o tamanho errado e simula a falha', () async {
      final gerador = GeradorDeEmbeddingFake(tamanhoDeEntrada: 112);

      expect(
        gerador.gerar(recorteDe(pessoaA, tamanho: 8)),
        throwsArgumentError,
      );

      gerador.falha = StateError('modelo quebrado');
      expect(gerador.gerar(recorteDe(pessoaA)), throwsStateError);
    });

    test('o capturador fake responde na ordem e guarda os pedidos', () async {
      final captura = CapturaDoRosto(
        frame: const FrameDeRostos(larguraBruta: 1, alturaBruta: 1, rostos: []),
      );
      final capturador = CapturadorDeRostoFake([
        captura,
        const FalhaNaCaptura('analise-pausada'),
      ]);
      const pedido = PedidoDeRecorte(tamanho: 112);

      expect(await capturador.capturar(pedido), same(captura));
      expect(capturador.capturar(pedido), throwsA(isA<FalhaNaCaptura>()));
      expect(capturador.capturar(pedido), throwsA(isA<FalhaNaCaptura>()));
      expect(capturador.pedidos, hasLength(3));
    });
  });
}
