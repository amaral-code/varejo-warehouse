-- Estado atual de cada pedido: a versão mais recente pelo instante de origem (não pela
-- ordem de chegada: uma versão atrasada pode chegar DEPOIS de uma mais nova).
-- Empate no mesmo instante: o status mais avançado do ciclo vence.
with versoes as (
    select
        *,
        max(dt_carga) over (partition by pedido_id) as dt_ultima_carga,
        min(atualizado_em) filter (where status = 'pago') over (partition by pedido_id) as pago_em,
        min(atualizado_em) filter (where status = 'entregue') over (partition by pedido_id) as entregue_em,
        row_number() over (
            partition by pedido_id
            order by atualizado_em desc,
                case status when 'cancelado' then 5 when 'entregue' then 4 when 'enviado' then 3
                            when 'pago' then 2 else 1 end desc
        ) as rn
    from {{ ref('stg_pedidos') }}
)

select
    pedido_id,
    cliente_id,
    criado_em,
    canal,
    cupom,
    status          as status_atual,
    atualizado_em   as status_atualizado_em,
    pago_em,
    entregue_em,
    dt_ultima_carga
from versoes
where rn = 1
