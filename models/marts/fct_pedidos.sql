{{
  config(
    materialized = 'incremental',
    unique_key = 'pedido_id',
    incremental_strategy = 'delete+insert',
    on_schema_change = 'fail'
  )
}}
-- Fato no grão PEDIDO: valores, pagamento e prazos. Mesma marca d'água por chegada
-- (dt_carga) e mesmo lookback do fato de itens; aqui pagamento novo também conta como novidade.
with pedidos as (
    select * from {{ ref('int_pedidos_atual') }}
    {% if is_incremental() %}
    where dt_ultima_carga >= (select max(dt_ultima_carga) from {{ this }}) - interval {{ var('lookback_dias') }} day
       or pedido_id in (
            select pedido_id from {{ ref('stg_pagamentos') }}
            where dt_carga >= (select max(dt_ultima_carga) from {{ this }}) - interval {{ var('lookback_dias') }} day
       )
    {% endif %}
),

itens as (
    select pedido_id,
           count(*)                                                      as itens,
           sum(quantidade)                                               as unidades,
           sum(quantidade * preco_unitario - coalesce(desconto, 0))      as valor_itens
    from {{ ref('stg_itens') }} as i
    -- mesmo critério do fato de itens: o que está na quarentena não soma
    where not exists (
        select 1 from {{ ref('qua_itens_invalidos') }} as q
        where q.pedido_id = i.pedido_id and q.item_seq = i.item_seq
    )
    group by 1
),

pagamentos as (
    select pedido_id,
           sum(valor)                                                    as valor_pago,
           count(*)                                                      as pagamentos,
           string_agg(distinct metodo, '+' order by metodo)              as metodos,
           max(dt_carga)                                                 as dt_ultimo_pagamento
    from {{ ref('stg_pagamentos') }}
    group by 1
)

select
    p.pedido_id,
    p.cliente_id,
    p.criado_em,
    p.criado_em::date                                                    as data_pedido,
    (strftime(p.criado_em::date, '%Y%m%d'))::integer               as data_sk,
    p.canal,
    p.cupom,
    p.status_atual                                                       as status,
    coalesce(i.itens, 0)::integer                                        as itens,
    coalesce(i.unidades, 0)::integer                                     as unidades,
    coalesce(i.valor_itens, 0)::decimal(14, 2)                           as valor_itens,
    coalesce(pg.valor_pago, 0)::decimal(14, 2)                           as valor_pago,
    pg.metodos,
    -- pago a mais/menos que os itens (tolerância de 1 centavo por arredondamento de parcelas)
    p.status_atual <> 'criado' and p.pago_em is not null
        and abs(coalesce(pg.valor_pago, 0) - coalesce(i.valor_itens, 0)) > 0.01  as pagamento_divergente,
    p.pago_em,
    p.entregue_em,
    date_diff('day', p.criado_em, p.entregue_em)::integer                as dias_ate_entrega,
    greatest(p.dt_ultima_carga, coalesce(pg.dt_ultimo_pagamento, p.dt_ultima_carga)) as dt_ultima_carga
from pedidos as p
left join itens as i using (pedido_id)
left join pagamentos as pg using (pedido_id)
