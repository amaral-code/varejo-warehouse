with origem as (
    select * from {{ source('landing', 'produtos') }}
    where dt <= '{{ var("carga_ate") }}'::date
)

select distinct on (produto_id, atualizado_em)
    try_cast(produto_id as bigint)           as produto_id,
    upper(trim(sku))                         as sku,
    trim(nome)                               as nome,
    {{ texto_normalizado('categoria') }}     as categoria,
    {{ parse_valor_brl('preco') }}           as preco,
    {{ parse_ts_origem('atualizado_em') }}   as atualizado_em,
    dt                                       as dt_carga
from origem
order by produto_id, atualizado_em, dt
