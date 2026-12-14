-- Dimensão de clientes SCD2. A primeira versão de cada cliente vale "desde sempre":
-- sem isso, um pedido anterior à primeira execução do snapshot não acharia o cliente.
with snap as (
    select
        *,
        row_number() over (partition by cliente_id order by dbt_valid_from) as versao
    from {{ ref('snap_clientes') }}
)

select
    md5(cliente_id::varchar || '|' || dbt_valid_from::varchar)            as cliente_sk,
    cliente_id,
    nome,
    email,
    cidade,
    uf,
    data_cadastro,
    versao::integer                                                       as versao,
    case when versao = 1 then timestamptz '1900-01-01 00:00:00+00' else dbt_valid_from end as valido_de,
    dbt_valid_to                                                          as valido_ate,
    dbt_valid_to is null                                                  as atual
from snap
