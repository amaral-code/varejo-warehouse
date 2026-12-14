{{
  config(
    materialized = 'incremental',
    unique_key = ['pedido_id', 'item_seq'],
    incremental_strategy = 'delete+insert',
    on_schema_change = 'fail'
  )
}}
-- Fato no grão ITEM DE PEDIDO. Incremental: a cada carga reprocessa os pedidos que tiveram
-- QUALQUER novidade desde a última carga, menos var('lookback_dias') de folga.
--
-- A marca d'água é o dia em que chegou a última novidade do pedido (cabeçalho, item ou
-- pagamento; ver int_pedidos_atual), não o instante do evento:
-- uma mudança de status que chega 7 dias atrasada tem evento antigo, mas chegada nova,
-- e por isso nunca escapa. O lookback cobre a partição reenviada/corrigida pela origem.
-- var('incremental_por') = 'evento' liga o filtro ingênuo por tempo de evento, só para
-- medir o que ele perde (docs/adr/0003).
with pedidos as (
    select * from {{ ref('int_pedidos_atual') }}
    {% if is_incremental() %}
        {% if var('incremental_por', 'carga') == 'evento' %}
    where status_atualizado_em >= (select max(status_atualizado_em) from {{ this }})
                                  - interval {{ var('lookback_dias') }} day
        {% else %}
    where dt_ultima_carga >= (select max(dt_ultima_carga) from {{ this }})
                             - interval {{ var('lookback_dias') }} day
        {% endif %}
    {% endif %}
),

itens as (
    select i.*
    from {{ ref('stg_itens') }} as i
    where i.motivo_invalido is null
      and i.pedido_id in (select pedido_id from pedidos)
)

select
    i.pedido_id,
    i.item_seq,
    p.criado_em,
    p.criado_em::date                                           as data_pedido,
    (strftime(p.criado_em::date, '%Y%m%d'))::integer      as data_sk,
    c.cliente_sk,
    pr.produto_sk,
    p.cliente_id,
    i.produto_id,
    p.canal,
    p.cupom,
    p.status_atual                                              as status_pedido,
    i.quantidade,
    i.preco_unitario,
    pr.preco_tabela                                             as preco_tabela_na_epoca,
    coalesce(i.desconto, 0)::decimal(14, 2)                     as desconto,
    (i.quantidade * i.preco_unitario)::decimal(14, 2)           as receita_bruta,
    (i.quantidade * i.preco_unitario - coalesce(i.desconto, 0))::decimal(14, 2) as receita_liquida,
    case when p.status_atual in ('pago', 'enviado', 'entregue')
         then (i.quantidade * i.preco_unitario - coalesce(i.desconto, 0))::decimal(14, 2)
         else 0::decimal(14, 2) end                             as receita_reconhecida,
    p.dt_ultima_carga,
    p.status_atualizado_em
from itens as i
inner join pedidos as p using (pedido_id)
-- SCD2: a versão do cliente e do produto VIGENTE no instante do pedido
left join {{ ref('dim_clientes') }} as c
       on p.cliente_id = c.cliente_id
      and p.criado_em >= c.valido_de
      and (c.valido_ate is null or p.criado_em < c.valido_ate)
inner join {{ ref('dim_produtos') }} as pr                    -- produto inexistente fica na quarentena
       on i.produto_id = pr.produto_id
      and p.criado_em >= pr.valido_de
      and (pr.valido_ate is null or p.criado_em < pr.valido_ate)
