{# Testes genéricos próprios (sem pacote externo): cada um devolve as linhas que falham. #}

{% test unique_combinacao(model, colunas) %}
select {{ colunas | join(', ') }}, count(*) as repeticoes
from {{ model }}
group by {{ colunas | join(', ') }}
having count(*) > 1
{% endtest %}

{% test expressao_verdadeira(model, column_name, expressao) %}
select * from {{ model }} where not ({{ expressao }})
{% endtest %}

{# SCD2: para cada chave, nenhuma vigência se sobrepõe e só uma está aberta #}
{% test vigencia_scd2(model, chave, de, ate) %}
with ordenado as (
    select {{ chave }}, {{ de }} as de, {{ ate }} as ate,
           lead({{ de }}) over (partition by {{ chave }} order by {{ de }}) as proximo_de
    from {{ model }}
)
select {{ chave }}, 'sobreposicao_ou_buraco' as problema from ordenado
where proximo_de is not null and ate is distinct from proximo_de
union all
select {{ chave }}, 'vigentes <> 1' from {{ model }}
group by {{ chave }} having count(*) filter (where {{ ate }} is null) <> 1
{% endtest %}
