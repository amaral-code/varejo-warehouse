-- Última versão de cada produto vista até var('carga_ate'): é o que o snapshot fotografa.
select * from {{ ref('stg_produtos') }}
qualify row_number() over (partition by produto_id order by atualizado_em desc) = 1
