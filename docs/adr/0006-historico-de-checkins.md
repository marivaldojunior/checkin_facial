# ADR 0006 — Histórico de check-ins num arquivo JSON, com retenção e minimização

- **Status:** aceito
- **Data:** 2026-11-30

## Contexto

Na Fase 5, o app registra cada tentativa de check-in com a data, a hora e o resultado. O histórico mostra o que aconteceu no aparelho: os check-ins aprovados, os rostos recusados e as provas de vida reprovadas.

O histórico é dado pessoal: ele diz quando a pessoa usou o app. Ele não é dado biométrico, porque não guarda o rosto nem o embedding. A decisão tem 4 partes: o que entra, o que cada registro guarda, por quanto tempo e onde.

## Decisão

1. **Só os estados finais do check-in entram.**
   - `registroDoCheckin` (no `_core`) converte `FluxoComparado` (aprovado, rosto diferente ou comparação indisponível) e `FluxoFalhou` (reprovado) em um registro. Os outros estados devolvem `null`.
   - Uma tentativa abandonada no meio (a pessoa sai da tela) não é um check-in e não entra.
   - O cadastro do rosto não entra: o histórico é de check-ins.
   - O controller grava **uma vez** por tentativa. "Tentar de novo" cria um fluxo novo, que grava o próprio registro.
2. **Minimização (LGPD, art. 6º, III).**
   - O registro guarda a data (UTC), o resultado, o motivo e o detalhe (os nomes dos enums). Ele não guarda a foto, o embedding nem o nome da pessoa.
   - A similaridade só é guardada no flavor dev, para calibrar o limiar (ADR 0005). No prod, ela não é guardada, porque o resultado já diz o necessário.
3. **Retenção (LGPD, art. 15).**
   - A `PoliticaDeRetencao` tira os registros com mais de 90 dias e guarda no máximo 1.000. Ela vale ao gravar e ao ler: um registro velho sai da tela mesmo sem um check-in novo.
   - Os valores são um exemplo para estudo. Num produto, a regra de negócio define o prazo (por exemplo, o tempo de guarda de um controle de ponto).
   - A pessoa pode apagar o histórico inteiro, com confirmação. O cadastro do rosto continua.
4. **Um arquivo JSON na pasta privada do app, e não um banco.**
   - `RepositorioDeHistoricoEmArquivo` grava `historico_de_checkins.json` em `getApplicationSupportDirectory` (a pasta `files` do app no Android).
   - **Escrita atômica:** o app grava um `.tmp` e troca o nome. O `rename` na mesma pasta é atômico, então um app morto no meio deixa o arquivo antigo inteiro ou o novo inteiro.
   - **Fila de operações:** cada leitura e escrita espera a anterior. Sem a fila, 2 gravações quase juntas leriam o mesmo arquivo, e a segunda apagaria o registro da primeira. Um teste grava 20 registros em paralelo.
   - **Formato versionado** (o mesmo padrão do App 5): o arquivo leva `formato: 1`. Um registro inválido é descartado, e os outros ficam. Um arquivo corrompido recomeça vazio, e o check-in não trava. Um arquivo de versão mais nova lança `HistoricoDeVersaoNova`: o app não regrava (nem apaga) um arquivo que não entende.
   - **Sem cifra:** o arquivo não tem dado biométrico. A pasta é privada do app, e o backup do Android está desligado (`allowBackup="false"`, ADR 0005). O embedding continua no Keystore.
   - A gravação não bloqueia a tela. Uma falha ao gravar não muda o resultado do check-in.

## Alternativas descartadas

- **Drift (SQLite).** O volume é pequeno (no máximo 1.000 linhas) e as consultas são só "listar" e "apagar". O Drift traria o `build_runner`, o código gerado e as migrações. O App 1 e o App 5 já estudam o Drift. Aqui o ponto de estudo é a escrita segura de um arquivo.
- **`shared_preferences`.** Ele serve para preferências pequenas. Uma lista que cresce a cada check-in não é uma preferência, e ele não tem escrita atômica de um valor grande.
- **`flutter_secure_storage` para o histórico.** O Keystore protege segredos pequenos, como a chave e o embedding. Cifrar dados que não são sensíveis só deixaria a leitura mais lenta.
- **Guardar a similaridade no prod.** Ela ajudaria numa auditoria, mas a LGPD pede o mínimo necessário. O resultado (aprovado ou não) já atende ao uso.

## Consequências

- O histórico fica só neste aparelho. Desinstalar o app apaga o histórico. Um envio para um servidor (como a fila do App 5) entraria numa fase futura.
- Renomear um valor dos enums `ResultadoDoCheckin`, `MotivoDaFalha` ou `MotivoDaIndisponibilidade` muda o arquivo. Um resultado desconhecido descarta o registro, e um motivo desconhecido só some da descrição.
- Com 1.000 registros, o arquivo tem cerca de 120 KB. Ler e gravar o arquivo inteiro a cada check-in continua rápido. Com um volume muito maior, o Drift volta a ser a escolha certa.

## Referências

- LGPD (Lei 13.709/2018), art. 6º, III (necessidade) e art. 15 (término do tratamento).
- `path_provider`: pub.dev/packages/path_provider
- Dart, `File.rename`: api.dart.dev/stable/dart-io/File/rename.html
