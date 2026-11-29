# ADR 0001 — Monorepo com pacote `_core` em Dart puro e plugin `_native`

- **Status:** aceito
- **Data:** 2026-11-29

## Contexto

Este é o App 3 do plano de estudos. Ele segue a mesma arquitetura do App 1 (leitor de documentos), para que você repita o padrão e compare os resultados.

## Decisão

1. Separar o código num monorepo (pub workspace + Melos):
   - `packages/checkin_facial_core`: Dart puro. Entidades, regras, interfaces e fakes.
   - `packages/checkin_facial_native`: plugin Flutter. Recursos nativos em Kotlin, ponte gerada pelo Pigeon.
   - `app`: UI, estado (Riverpod) e os adaptadores das interfaces do `_core`.
2. O Kotlin só entrega dados crus. O Dart decide o que os dados significam.
3. Usar Pigeon (canais tipados) em vez de `MethodChannel` com `Map<String, dynamic>`.
4. Usar os flavors `dev` e `prod`. O `dev` tem ferramentas de depuração.

## Consequências

- As regras rodam com `dart test`, sem aparelho e sem Flutter.
- O app é testado com fakes das interfaces do `_core`.
- A Fase 0 tem só a ponte mínima (permissão ou estado do recurso nativo). Cada fase adiciona métodos ao contrato em `pigeons/plataforma_api.dart`.
