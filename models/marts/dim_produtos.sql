-- Dimensão de produtos SCD2: o fato guarda a versão vigente na data do pedido
-- (preço de tabela na época), não o preço de hoje.
with snap as (
    select
        *,
        row_number() over (partition by produto_id order by dbt_valid_from) as versao
    from {{ ref('snap_produtos') }}
)

select
    md5(produto_id::varchar || '|' || dbt_valid_from::varchar)            as produto_sk,
    produto_id,
    sku,
    nome,
    categoria,
    preco                                                                 as preco_tabela,
    versao::integer                                                       as versao,
    case when versao = 1 then timestamptz '1900-01-01 00:00:00+00' else dbt_valid_from end as valido_de,
    dbt_valid_to                                                          as valido_ate,
    dbt_valid_to is null                                                  as atual
from snap
