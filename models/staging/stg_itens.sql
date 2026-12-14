-- Itens tipados. Itens inválidos (quantidade <= 0, preço ilegível) ficam marcados aqui e
-- vão para a quarentena; os marts só leem os válidos.
with origem as (
    select * from {{ source('landing', 'itens') }}
    where dt <= '{{ var("carga_ate") }}'::date
)

select
    try_cast(pedido_id as bigint)                  as pedido_id,
    try_cast(item_seq as integer)                  as item_seq,
    try_cast(produto_id as bigint)                 as produto_id,
    try_cast(quantidade as integer)                as quantidade,
    {{ parse_valor_brl('preco_unitario') }}        as preco_unitario,
    {{ parse_valor_brl('desconto') }}              as desconto,
    dt                                             as dt_carga,
    case
        when try_cast(quantidade as integer) is null or try_cast(quantidade as integer) <= 0 then 'quantidade_invalida'
        when {{ parse_valor_brl('preco_unitario') }} is null then 'preco_ilegivel'
    end                                            as motivo_invalido
from origem
