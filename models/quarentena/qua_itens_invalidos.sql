-- Itens que não entram no fato, com o motivo. Nada some sem rastro: a quarentena é
-- monitorada (teste com severidade warn) e o volume aparece no dbt docs.
select
    i.*,
    coalesce(i.motivo_invalido, 'produto_inexistente') as motivo
from {{ ref('stg_itens') }} i
left join {{ ref('int_produtos_atual') }} p using (produto_id)
where i.motivo_invalido is not null
   or p.produto_id is null
