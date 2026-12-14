{{ config(severity='warn', warn_if='>0') }}
-- Pagamento diferente do valor dos itens é esperado em pequena escala (estorno parcial,
-- arredondamento); acima de 2 % dos pedidos pagos vira alerta para o time financeiro.
select count(*) filter (where pagamento_divergente) * 100.0 / count(*) as pct_divergente
from {{ ref('fct_pedidos') }}
where pago_em is not null
having count(*) filter (where pagamento_divergente) * 100.0 / count(*) > 2
