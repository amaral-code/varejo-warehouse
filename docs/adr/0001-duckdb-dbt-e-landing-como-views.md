# 0001: DuckDB + dbt, com a landing zone lida por views

- Status: aceito
- Data: 2026-12-14

## Contexto
O projeto precisa rodar inteiro no notebook de quem avalia e no CI gratuito, com milhões
de linhas, sem conta em nuvem. As fontes chegam como Parquet particionado por dia de
exportação (`dt=AAAA-MM-DD`), do jeito que um lake entrega.

## Decisão
- DuckDB como motor: colunar, vetorizado, lê Parquet direto e cabe num arquivo.
- dbt para modelagem, testes, snapshots, contratos e documentação.
- A landing vira views (`landing.*` sobre `read_parquet(..., hive_partitioning=true)`),
  criadas no `on-run-start`, e não `external sources`. Assim os unit tests do dbt
  conseguem introspectar as colunas e o `dbt docs` mostra a fonte com tipos.
- `var('carga_ate')` filtra `dt <= carga_ate` em todo o staging: é o "relógio" que
  permite simular a produção dia após dia (`scripts/backfill.sh`).

## Consequências
- Troca de motor (Snowflake, BigQuery) exige rever as macros `parse_*` e o
  `generate_series` da `dim_datas`; o resto é SQL padrão.
- DuckDB é um processo só: não há concorrência de escrita. Aceitável para um warehouse
  de lote; dois backfills em paralelo usam arquivos e `target/` separados.
