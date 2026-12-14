# 0002: SCD2 via snapshot do dbt, com a primeira versão valendo desde 1900

- Status: aceito
- Data: 2026-12-14

## Contexto
Cliente muda de cidade e de e-mail; produto muda de preço e categoria. A receita por
região ou por faixa de preço tem de usar o atributo **da época do pedido**, não o de hoje.

## Decisão
- `dbt snapshot` com estratégia `timestamp` sobre `int_clientes_atual` /
  `int_produtos_atual`, `updated_at = atualizado_em` (instante da origem, não da carga).
- A granularidade do histórico é a da carga: duas mudanças do mesmo cliente entre duas
  cargas viram uma versão só. Documentado e aceito; para granularidade total seria preciso
  modelar o log de alterações da origem.
- A primeira versão de cada chave vale desde `1900-01-01`, não desde a primeira carga.
  Sem isso, pedidos anteriores ao primeiro snapshot (carga histórica) ficariam sem
  dimensão no join `criado_em between valido_de and valido_ate`.
- `dbt_valid_to_current: null` e teste genérico `vigencia_scd2`: sem buraco, sem
  sobreposição e exatamente uma versão aberta por chave.

## Consequências
- A chave substituta é `md5(id || dbt_valid_from)`: estável entre reconstruções do mesmo
  histórico, mas muda se o histórico for refeito com outro calendário de cargas.
- Reconstruir do zero exige o backfill (andar no tempo); um `dbt build` único gera só a
  versão atual. O CI da `main` faz o backfill completo.
