-- Última versão de cada cliente vista até var('carga_ate'): é o que o snapshot fotografa.
select * from {{ ref('stg_clientes') }}
qualify row_number() over (partition by cliente_id order by atualizado_em desc) = 1
