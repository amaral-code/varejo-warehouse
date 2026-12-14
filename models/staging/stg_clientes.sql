-- Uma linha por versão do cliente. E-mail e UF padronizados; o snapshot decide a vigência.
with origem as (
    select * from {{ source('landing', 'clientes') }}
    where dt <= '{{ var("carga_ate") }}'::date
)

select distinct on (cliente_id, atualizado_em)
    try_cast(cliente_id as bigint)            as cliente_id,
    regexp_replace(trim(nome), '\s+', ' ', 'g') as nome,
    {{ texto_normalizado('email') }}          as email,
    trim(cidade)                              as cidade,
    upper(trim(uf))                           as uf,
    try_cast(data_cadastro as date)           as data_cadastro,
    {{ parse_ts_origem('atualizado_em') }}    as atualizado_em,
    dt                                        as dt_carga
from origem
order by cliente_id, atualizado_em, dt
