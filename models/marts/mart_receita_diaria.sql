-- Receita por dia e canal, a partir do fato de itens. Tabela pequena, recriada inteira
-- a cada carga: recalcular 2 anos agregados custa menos que manter outro incremental.
select
    f.data_pedido,
    d.ano,
    d.mes,
    d.dia_semana_abrev,
    d.black_friday,
    f.canal,
    count(distinct f.pedido_id)                                    as pedidos,
    sum(f.quantidade)::bigint                                      as unidades,
    sum(f.receita_bruta)::decimal(16, 2)                           as receita_bruta,
    sum(f.desconto)::decimal(16, 2)                                as descontos,
    sum(f.receita_reconhecida)::decimal(16, 2)                     as receita_reconhecida,
    (sum(f.receita_reconhecida) / nullif(count(distinct f.pedido_id) filter (
        where f.receita_reconhecida > 0), 0))::decimal(14, 2)      as ticket_medio
from {{ ref('fct_itens_pedido') }} as f
inner join {{ ref('dim_datas') }} as d on f.data_sk = d.data_sk
group by all
