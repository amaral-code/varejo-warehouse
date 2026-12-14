{{ config(severity='warn') }}
-- Alarme, não bloqueio: mais de 1 % dos itens na quarentena indica problema na origem.
select count(*) filter (where q.pedido_id is not null) * 100.0 / count(*) as pct_quarentena
from {{ ref('stg_itens') }} as s
left join {{ ref('qua_itens_invalidos') }} as q on s.pedido_id = q.pedido_id and s.item_seq = q.item_seq
having count(*) filter (where q.pedido_id is not null) * 100.0 / count(*) > 1
