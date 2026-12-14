-- Uma linha por VERSÃO do pedido (cada mudança de status), tipada, sem as duplicatas de reenvio.
-- A versão atual de cada pedido é decidida em int_pedidos_atual.
with origem as (
    select * from {{ source('landing', 'pedidos') }}
    where dt <= '{{ var("carga_ate") }}'::date
),

tipado as (
    select
        try_cast(pedido_id as bigint)            as pedido_id,
        try_cast(cliente_id as bigint)           as cliente_id,
        {{ parse_ts_origem('criado_em') }}       as criado_em,
        {{ texto_normalizado('canal') }}         as canal,
        nullif(upper(trim(cupom)), '')           as cupom,
        {{ texto_normalizado('status') }}        as status,
        {{ parse_ts_origem('atualizado_em') }}   as atualizado_em,
        dt                                       as dt_carga
    from origem
)

-- duplicata de reenvio: mesma versão (pedido, status, instante) mais de uma vez
select distinct on (pedido_id, status, atualizado_em) *
from tipado
order by pedido_id, status, atualizado_em, dt_carga
