with origem as (
    select * from {{ source('landing', 'pagamentos') }}
    where dt <= '{{ var("carga_ate") }}'::date
)

select distinct on (pagamento_id)
    try_cast(pagamento_id as bigint)       as pagamento_id,
    try_cast(pedido_id as bigint)          as pedido_id,
    {{ texto_normalizado('metodo') }}      as metodo,
    {{ parse_valor_brl('valor') }}         as valor,
    {{ parse_ts_origem('pago_em') }}       as pago_em,
    dt                                     as dt_carga
from origem
order by pagamento_id, dt
