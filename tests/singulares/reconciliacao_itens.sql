-- Conservação: todo item válido da staging está no fato OU na quarentena, nunca nos dois
-- e nunca em nenhum. Falha = linha perdida (ou duplicada) pelo incremental.
with staging as (select pedido_id, item_seq from {{ ref('stg_itens') }}),
destino as (
    select pedido_id, item_seq, 'fato' as onde from {{ ref('fct_itens_pedido') }}
    union all
    select pedido_id, item_seq, 'quarentena' from {{ ref('qua_itens_invalidos') }}
)

select s.pedido_id, s.item_seq, count(d.onde) as destinos
from staging as s
left join destino as d on s.pedido_id = d.pedido_id and s.item_seq = d.item_seq
group by s.pedido_id, s.item_seq
having count(d.onde) <> 1
