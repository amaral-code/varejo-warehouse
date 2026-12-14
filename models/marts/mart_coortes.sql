-- Retenção por coorte mensal: % dos clientes que fizeram o 1º pedido pago no mês M
-- e voltaram a comprar k meses depois. Só pedidos com receita reconhecida contam.
with compras as (
    select cliente_id, date_trunc('month', data_pedido)::date as mes
    from {{ ref('fct_pedidos') }}
    where status in ('pago', 'enviado', 'entregue')
    group by all
),

primeira as (
    select cliente_id, min(mes) as coorte
    from compras
    group by 1
),

atividade as (
    select p.coorte,
           date_diff('month', p.coorte, c.mes) as meses_desde_inicio,
           count(distinct c.cliente_id)        as clientes_ativos
    from compras as c
    inner join primeira as p using (cliente_id)
    group by all
)

select
    coorte,
    meses_desde_inicio,
    clientes_ativos,
    first_value(clientes_ativos) over (partition by coorte order by meses_desde_inicio) as tamanho_coorte,
    round(100.0 * clientes_ativos
          / first_value(clientes_ativos) over (partition by coorte order by meses_desde_inicio), 1) as retencao_pct
from atividade
