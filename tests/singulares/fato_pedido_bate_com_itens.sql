-- Os dois fatos são incrementais e independentes: o valor do pedido tem de ser a soma
-- dos seus itens no fato de itens (mesmos filtros de quarentena).
select p.pedido_id, p.valor_itens, sum(i.receita_liquida) as soma_itens
from {{ ref('fct_pedidos') }} as p
inner join {{ ref('fct_itens_pedido') }} as i on p.pedido_id = i.pedido_id
group by p.pedido_id, p.valor_itens
having p.valor_itens <> sum(i.receita_liquida)
