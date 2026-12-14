-- Estado atual de cada pedido: a versão mais recente pelo instante de origem (não pela
-- ordem de chegada: uma versão atrasada pode chegar DEPOIS de uma mais nova).
-- Empate no mesmo instante: o status mais avançado do ciclo vence.
-- dt_ultima_carga = último dia em que chegou QUALQUER novidade do pedido (cabeçalho, item
-- ou pagamento): é a marca d'água única dos fatos incrementais (ADR 0003).
with chegadas as (
    select pedido_id, max(dt_carga) as dt_carga
    from (
        select pedido_id, dt_carga from {{ ref('stg_itens') }}
        union all
        select pedido_id, dt_carga from {{ ref('stg_pagamentos') }}
    ) as filhos
    group by pedido_id
),

versoes as (
    select
        *,
        max(dt_carga) over (partition by pedido_id) as dt_ultima_versao,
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
    versoes.pedido_id,
    cliente_id,
    criado_em,
    canal,
    cupom,
    status          as status_atual,
    atualizado_em   as status_atualizado_em,
    pago_em,
    entregue_em,
    greatest(versoes.dt_ultima_versao, coalesce(chegadas.dt_carga, versoes.dt_ultima_versao)) as dt_ultima_carga
from versoes
left join chegadas on versoes.pedido_id = chegadas.pedido_id
where versoes.rn = 1
