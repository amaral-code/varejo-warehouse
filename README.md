# varejo-warehouse

[![ci](https://github.com/amaral-code/varejo-warehouse/actions/workflows/ci.yml/badge.svg)](https://github.com/amaral-code/varejo-warehouse/actions/workflows/ci.yml)

Data warehouse de um varejo online com **dbt + DuckDB**. A landing zone tem a sujeira de um
ERP de verdade: reenvios duplicados, datas em dois formatos, `R$ 1.234,56`, exportação
atrasada e órfãos. Por cima dela vêm:

- staging que tipa e deduplica;
- dimensões **SCD2**;
- fatos **incrementais que não perdem dado atrasado**;
- quarentena com o motivo de cada linha;
- contratos e testes de reconciliação.

Tudo roda num notebook: 5 milhões de pedidos em 1 minuto.

## Em 4 comandos

```bash
make setup                    # dbt-duckdb, sqlfluff, ruff
make dados PEDIDOS=50000      # landing zone determinística em data/landing (padrão: 5 M)
make backfill                 # 24 cargas mensais: dá histórico ao SCD2 e exercita o incremental
make verificar                # prova: incremental == full-refresh
```

`make build` faz uma carga única, `make docs` gera o dbt docs e `make lint` roda sqlfluff + ruff.

## Linhagem

```mermaid
flowchart LR
    subgraph landing [landing: Parquet particionado por dt]
        L1[pedidos] & L2[itens] & L3[pagamentos] & L4[clientes] & L5[produtos]
    end
    L1 --> SP[stg_pedidos] --> IP[int_pedidos_atual]
    L2 --> SI[stg_itens] --> IP
    L3 --> SG[stg_pagamentos] --> IP
    L4 --> SC[stg_clientes] --> IC[int_clientes_atual] --> SNC[(snap_clientes)] --> DC[dim_clientes]
    L5 --> SR[stg_produtos] --> IR[int_produtos_atual] --> SNP[(snap_produtos)] --> DP[dim_produtos]
    SI --> Q[qua_itens_invalidos]
    IP & SI & DC & DP --> FI[fct_itens_pedido]
    IP & SI & SG & Q --> FP[fct_pedidos]
    FI --> MR[mart_receita_diaria]
    FP --> MC[mart_coortes]
    DD[dim_datas] --> MR
```

| Camada | Materialização | O que resolve |
|---|---|---|
| `staging` | view | Tipos; `R$ 1.234,56` vira `decimal`; data legada `DD/MM/AAAA HH:MI` (horário de SP); `canal` e `UF` normalizados; duplicata de reenvio removida |
| `intermediate` | view | Estado atual do pedido **pelo instante de origem**, não pela ordem de chegada; marca d'água da última novidade |
| `snapshots` | snapshot | SCD2 de clientes (cidade, e-mail) e de produtos (preço, categoria) |
| `marts` | table / incremental | Dimensões, fatos e agregados com **contrato**: tipos e `not null` impostos no build |
| `quarentena` | table | O que não entra no fato, com o motivo; nada some sem rastro |

## A parte difícil: dado que chega atrasado

A exportação chega assim:

| Atraso | % das linhas |
|---|---:|
| mesmo dia | 95 % |
| 1 a 3 dias | 4,8 % |
| 5 a 10 dias | 0,2 % |

Um `status = entregue` de março pode chegar em abril. O filtro de livro-texto
`where atualizado_em > max(atualizado_em)` perde essas linhas para sempre.

Aqui a marca d'água é o **dia em que chegou a última novidade do pedido**: cabeçalho, item ou
pagamento, com 3 dias de folga. A estratégia é `delete+insert` do pedido inteiro
([ADR 0003](docs/adr/0003-incremental-por-data-de-chegada-com-lookback.md)).

A prova está em `scripts/verificar_incremental.sh`, que roda no CI:

1. 24 cargas mensais com dados atrasados;
2. `--full-refresh` sobre o mesmo histórico;
3. comparação linha a linha com `EXCEPT ALL`.

| Marca d'água | `fct_itens_pedido`: só no incremental | `fct_itens_pedido`: só no full-refresh | `fct_pedidos` |
|---|---:|---:|---:|
| **data de chegada (adotada)** | **0** | **0** | **0 / 0** |
| instante do evento (ingênua) | 46 linhas desatualizadas | 51 linhas perdidas | 0 / 0 |

A primeira versão usava só a chegada do *cabeçalho*. O teste `reconciliacao_itens` exige que
todo item da staging esteja no fato **ou** na quarentena, exatamente uma vez. Ele falhou no CI
com 3 itens perdidos: itens que chegaram depois do pedido, sem o pedido mudar. A correção levou
a marca d'água para `int_pedidos_atual` e ganhou um unit test próprio.

## Números (DuckDB, 4 vCPUs, 15 GB)

| | 50 mil pedidos (CI) | 5 milhões de pedidos |
|---|---:|---:|
| linhas na landing | 0,37 M | 38,8 M |
| tamanho da landing (Parquet zstd) | 29 MB | 465 MB |
| gerar a landing | 2 s | 52 s |
| `dbt build` completo (66 nós) | 8 s | 60 s |
| fatos em `--full-refresh` | | 42 s |
| fatos em carga incremental diária | | 32 s |
| linhas em `fct_itens_pedido` | 124,8 mil | 12,47 M |
| itens em quarentena | 226 | 26.078 |

A carga diária é só 25 % mais rápida que o full-refresh. O motivo: o staging é view, então a
deduplicação de 19 M versões de pedido roda a cada carga. O próximo passo seria um staging
incremental por `dt`; ficou de fora para manter o staging sem estado.

## Qualidade

- **66 nós no build**: 16 modelos, 2 snapshots, 4 unit tests, 43 testes genéricos e singulares e o hook que monta a landing.
- **Contratos** em `fct_itens_pedido`, `fct_pedidos` e `mart_receita_diaria`: tipo e `not null`
  são verificados antes de gravar. Mudança de schema no incremental falha
  (`on_schema_change: fail`).
- **Testes próprios**, sem pacote externo:
  - `unique_combinacao`;
  - `expressao_verdadeira`;
  - `vigencia_scd2`: sem buraco, sem sobreposição e uma versão aberta por chave.
- **Reconciliação**:
  - conservação: staging = fato + quarentena;
  - fato de pedido = soma dos itens;
  - mart = fato.

  O volume da quarentena e a divergência de pagamento são `warn`, não bloqueio.
- **Unit tests**:
  - parsing de valor em BRL;
  - data legada com dedup;
  - versão atrasada que não "volta" o status;
  - item atrasado que move a marca d'água.
- **Lint**: sqlfluff (dialeto duckdb, templater dbt) e ruff.

## CI

| Evento | O que roda |
|---|---|
| push na `main` | Lint, backfill de 24 meses, testes, prova incremental == full-refresh e dbt docs. Publica `manifest.json` e o warehouse como artefato |
| pull request | **Slim CI**: baixa o estado da `main` e roda só `state:modified+` com `--defer` (3 nós numa mudança de mart, em vez de 66) |

## Decisões

| ADR | Decisão |
|---|---|
| [0001](docs/adr/0001-duckdb-dbt-e-landing-como-views.md) | DuckDB + dbt, landing como views, `carga_ate` como relógio |
| [0002](docs/adr/0002-scd2-por-snapshot-e-primeira-versao-desde-1900.md) | SCD2 por snapshot; a 1ª versão vale desde 1900 |
| [0003](docs/adr/0003-incremental-por-data-de-chegada-com-lookback.md) | Incremental pela data de chegada, com lookback |
| [0004](docs/adr/0004-gerador-deterministico-e-decimal.md) | Gerador determinístico por hash; dinheiro em `DECIMAL` |

## Estrutura

```
gerador/        landing zone sintética (DuckDB SQL, determinística)
macros/         parse de BRL e data legada, views da landing, testes genéricos
models/         staging → intermediate → marts / quarentena
snapshots/      SCD2
tests/          testes singulares de reconciliação
scripts/        backfill.sh (anda no tempo), verificar_incremental.sh
docs/adr/       decisões
```
