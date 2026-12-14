-- O mart agregado não pode divergir do fato que ele resume.
select
    (select sum(receita_reconhecida) from {{ ref('mart_receita_diaria') }}) as mart,
    (select sum(receita_reconhecida) from {{ ref('fct_itens_pedido') }}) as fato
where mart is distinct from fato
