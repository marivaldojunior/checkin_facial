# Check-in facial com prova de vida

App 3 do plano de estudos de Flutter com visão computacional e IA. O app pede ações aleatórias (piscar, sorrir, virar a cabeça) para confirmar uma pessoa real, e depois compara o rosto com o rosto cadastrado. Neste app, a IA roda no lado Dart.

**Fase atual:** Fase 4 — Reconhecimento: depois da qualidade e da prova de vida, o Kotlin recorta e alinha o rosto pelos olhos, e o Dart gera o embedding com o `tflite_flutter` num isolate. O cadastro guarda só a média normalizada de 3 amostras, cifrada no Keystore, com termo de consentimento (LGPD). O check-in compara por similaridade de cosseno (ADR 0005). As caixas e os contornos ficam alinhados em todas as rotações (ADR 0004).

**Próximo passo:** Fase 5 — Histórico: registro dos check-ins com data, hora e resultado.

**Modelo:** o repositório não traz o arquivo do modelo. Siga o [README da pasta de modelos](app/assets/modelos/README.md) e copie um MobileFaceNet TFLite para `app/assets/modelos/mobilefacenet.tflite`. Sem o arquivo, o app mostra "Modelo ausente". Depois, calibre o limiar com o procedimento do ADR 0005.

**Conferir no aparelho:** o sinal do ângulo Y para "esquerda" (`LimiaresProvaDeVida.sinalYParaEsquerda`) e se o `idDeRastreio` vem preenchido com o contorno ligado. Veja o [ADR 0002](docs/adr/0002-maquina-de-estados-prova-de-vida.md).

Módulos do `scanner-vc-ia-rfid` estudados neste app: `vision-faces`.

## Arquitetura

```
checkin_facial/
├── app/                                 # Flutter: UI, estado (Riverpod), adaptadores
├── packages/
│   ├── checkin_facial_core/          # Dart puro: domínio, regras, interfaces, fakes
│   └── checkin_facial_native/        # Plugin Android: Kotlin + ponte Pigeon
│       └── pigeons/plataforma_api.dart  # Contrato da ponte (fonte do código gerado)
├── docs/adr/                            # Decisões técnicas
└── pubspec.yaml                         # Pub workspace + scripts do Melos
```

| Dart (Flutter) | Kotlin (plugin) |
| --- | --- |
| Máquina de estados dos desafios (Riverpod) | Preview e análise com CameraX (câmera frontal) |
| Filtros de qualidade (tamanho, ângulo, olhos abertos) | ML Kit Face Detection: landmarks, classificação, ângulos de Euler |
| Embedding do rosto com `tflite_flutter` num `Isolate` | Recorte e alinhamento do rosto no frame |
| Comparação por similaridade de cosseno | — |
| Armazenamento do embedding com `flutter_secure_storage` | — |

## Requisitos

- Flutter 3.50 (Dart 3.14) ou mais novo.
- JDK 17 ou mais novo.
- Um aparelho Android físico.

## Como rodar

1. Instale as dependências na raiz do monorepo:

   ```powershell
   flutter pub get
   ```

2. Conecte o aparelho Android com a depuração USB ligada.

3. Rode o app no flavor dev:

   ```powershell
   cd app; flutter run --flavor dev
   ```

## Comandos

| Comando | O que faz |
| --- | --- |
| `dart run melos run analyze` | Análise estática em todos os pacotes. |
| `dart run melos run test` | Todos os testes. |
| `dart run melos run pigeon` | Gera de novo o código da ponte depois de mudar `pigeons/plataforma_api.dart`. |
| `flutter run --flavor prod --release` | Roda o flavor prod (rode dentro de `app/`). |

## Flavors

| Flavor | Nome no aparelho | Diferenças |
| --- | --- | --- |
| `dev` | Check-in DEV | Faixa "DEV" e ferramentas de depuração. Flavor padrão. |
| `prod` | Check-in facial | Sem ferramentas de depuração. |

O release ainda assina com a chave de debug. Configure uma chave de release antes de publicar.

## Coordenadas em todas as rotações

O app usa a mesma base de câmera da Fase 2 do [tradutor_visual](https://github.com/marivaldojunior/tradutor_visual). Veja o [ADR 0004](docs/adr/0004-base-de-camera-nova.md).

- O `targetRotation` do Preview e da ImageAnalysis segue o display, com um `DisplayListener`.
- O Kotlin envia o tamanho bruto da imagem, a `rotationDegrees` e a lente. O `ConversorDeCoordenadas` do `_core` converte a caixa e os contornos do rosto.
- A câmera frontal é fixa. O espelho é só do desenho: a prova de vida e a qualidade usam o ângulo Y que o ML Kit mede.
- A qualidade mede o tamanho do rosto com o tamanho da imagem em pé, também em paisagem.

## Roadmap

- [x] **Fase 0 — Estrutura:** monorepo, flavors, CI e ponte mínima com o Kotlin.
- [x] **Fase 1 — Detecção:** contorno do rosto, ângulos e probabilidades de sorriso e olhos abertos na tela.
- [x] **Fase 2 — Prova de vida:** máquina de estados com 3 desafios aleatórios e timeout por desafio.
- [x] **Fase 3 — Qualidade:** recusa de captura com rosto pequeno, inclinado ou com pouca luz.
- [x] **Fase 4 — Reconhecimento:** cadastro do rosto, geração do embedding e comparação 1:1.
- [ ] **Fase 5 — Histórico:** registro dos check-ins com data, hora e resultado.

## Cuidados

- **Guarde** só o embedding, nunca a foto. Use criptografia (Android Keystore por meio do `flutter_secure_storage`).
- **Mostre** um termo de consentimento antes do cadastro. Biometria é dado pessoal sensível na LGPD.
- **Documente** o limite da solução: esta prova de vida é simples e não resiste a ataques com vídeo.
