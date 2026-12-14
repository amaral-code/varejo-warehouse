-- Itens que não entram no fato, com o motivo. Nada some sem rastro: a quarentena é
-- monitorada (teste com severidade warn) e o volume aparece no dbt docs.
--   quantidade_invalida  quantidade <= 0 na origem (erro do sistema de pedidos)
--   produto_inexistente  produto_id sem cadastro (órfão)
--   pedido_sem_cabecalho o item chegou antes do pedido: sai da quarentena sozinho quando
--                        o cabeçalho chegar, porque a carga do pedido dispara o incremental
select
    i.*,
    case
        when i.motivo_invalido is not null then i.motivo_invalido
        when p.produto_id is null then 'produto_inexistente'
        else 'pedido_sem_cabecalho'
    end as motivo
from {{ ref('stg_itens') }} as i
left join {{ ref('int_produtos_atual') }} as p using (produto_id)
left join {{ ref('int_pedidos_atual') }} as o using (pedido_id)
where i.motivo_invalido is not null
   or p.produto_id is null
   or o.pedido_id is null
