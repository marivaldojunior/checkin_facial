## 0.7.0

- Fase 5 — Histórico (ADR 0006): `RegistroDeCheckin` (data em UTC, resultado, motivo, detalhe e a similaridade só quando o app pede) e `ResultadoDoCheckin`.
- `registroDoCheckin` converte só os estados finais do check-in (`FluxoComparado` e `FluxoFalhou`) em registro.
- `PoliticaDeRetencao` (90 dias e 1.000 registros por padrão), `ResumoDoHistorico` e o JSON versionado (`codificarHistorico`, `decodificarHistorico`, `HistoricoDeVersaoNova`), com leitura tolerante por registro.
- `RepositorioDeHistorico` com fake.

## 0.6.0

- Fase 4 — Reconhecimento (ADR 0005): `Embedding` com normalização L2 e `similaridadeCosseno` (movida para `reconhecimento/embedding.dart`).
- `GeradorDeEmbedding` (interface), `GeradorDeEmbeddingFake` determinístico, `prepararEntrada` e `NormalizacaoDePixels`, e a disponibilidade do modelo `sealed` (`ModeloPronto`, `ModeloAusente`, `ModeloInvalido`).
- `CapturadorDeRosto`, `PedidoDeRecorte` com o `GabaritoDosOlhos.arcFace`, `RostoRecortado` e `CapturaDoRosto`.
- `Cadastro` com a média normalizada das amostras, a consistência, a data do consentimento e o JSON versionado. `RepositorioDeCadastro` com fake.
- `ComparadorDeRostos` com o limiar 0,5 e o resultado `sealed` (`MesmaPessoa`, `OutraPessoa`, `ComparacaoIndisponivel`).
- `FluxoBiometrico`: qualidade → prova de vida → posicionar → capturar → cadastrar (3 amostras) ou comparar (1 amostra).

## 0.5.0

- Base de câmera nova, copiada da Fase 2 do App 2 (ADR 0004): o `ConversorDeCoordenadas` cobre as rotações 0/90/180/270, o espelho da câmera frontal e os modos FILL_CENTER e FIT_CENTER, e converte as caixas e os contornos. O `FrameDeRostos` carrega o tamanho bruto, a rotação, a lente e a resolução do Preview de cada frame. Novos tipos: `Retangulo`, `RotacaoDaImagem`, `ModoDeEscala`, `LenteDaCamera` e `ControleDaCamera`. O `Ponto` foi para `coordenadas/geometria.dart`.
- A qualidade mede a fração do rosto e a margem da borda com o tamanho em pé (`larguraEmPe`/`alturaEmPe`).

## 0.4.0

- Fase 3 — Qualidade: `AvaliadorDeQualidade`, com os limites em `LimitesDeQualidade` (fração do rosto, bordas, ângulos X, Y e Z, luz e 1 rosto só) e o resultado `sealed` (`QualidadeAprovada` ou `QualidadeRecusada` com os motivos).
- Estabilidade: a qualidade fica aprovada só depois de N frames bons seguidos.
- `FrameDeRostos.luminanciaMedia`: a média do plano Y que o Kotlin mede.
- A `ProvaDeVida` só começa e só continua com a qualidade aprovada. A perda de qualidade gera o estado `DesafioPausado`, com o prazo congelado e um limite total de pausa (ADR 0003).

## 0.3.0

- Fase 2 — Prova de vida: `ProvaDeVida`, uma máquina de estados (`sealed class EstadoProvaDeVida`) com 3 desafios em ordem aleatória e prazo por desafio.
- Detectores dos desafios (`DetectorDePiscada`, `DetectorDeSorriso`, `DetectorDeVirada`) com os limiares em `LimiaresProvaDeVida`.
- Reprovação por tempo esgotado, por troca do rosto (`idDeRastreio`) e por mais de 1 rosto.
- `Random` e relógio injetáveis, para testes determinísticos.

## 0.2.0

- Fase 1 — Detecção: câmera frontal, contorno do rosto, ângulos de Euler e probabilidades de sorriso e olhos abertos na tela.

## 0.1.0

- Fase 0: estrutura inicial.
