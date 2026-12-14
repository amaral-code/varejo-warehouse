# Changelog

Formato: [Keep a Changelog](https://keepachangelog.com/pt-BR/1.1.0/), versões em [SemVer](https://semver.org/lang/pt-BR/).

## [1.0.0] - 2026-12-14
### Adicionado
- CI: lint, backfill de 24 meses, prova incremental == full-refresh e dbt docs na `main`;
  slim CI (`state:modified+` com `--defer`) nos pull requests.
- `scripts/verificar_incremental.sh` e alvos `make build/test/lint/docs/backfill/verificar`.
- ADRs 0001 a 0004; README com linhagem, prova do incremental e números com 5 M de pedidos.
### Corrigido
- Item que chega depois do pedido (sem o pedido mudar) escapava do incremental. A marca
  d'água agora é a última chegada de cabeçalho, item ou pagamento (`int_pedidos_atual`).

## [0.3.0] - 2026-12-14
### Adicionado
- `fct_itens_pedido` e `fct_pedidos` incrementais (`delete+insert`) por data de chegada com
  lookback de 3 dias; joins SCD2 pela versão vigente no instante do pedido.
- `mart_receita_diaria` e `mart_coortes`.
- Contratos impostos, testes de vigência SCD2 e testes singulares de reconciliação.
- sqlfluff (templater dbt) e ruff.

## [0.2.0] - 2026-12-14
### Adicionado
- Snapshots SCD2 de clientes e produtos; `dim_clientes`, `dim_produtos` e `dim_datas`.
- Quarentena de itens com motivo; `scripts/backfill.sh` que anda mês a mês.

## [0.1.0] - 2026-12-14
### Adicionado
- Gerador determinístico da landing zone suja (Parquet particionado por `dt`).
- Projeto dbt com landing como views, staging tipado e deduplicado, estado atual do pedido
  pelo instante de origem, testes genéricos próprios e unit tests.
