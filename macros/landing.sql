{#
  A landing vira views no schema `landing` antes de cada execução. Assim a source é uma
  relação de verdade: unit tests conseguem ler suas colunas e o dbt docs as documenta.
  O caminho vem de var('landing'), então o CI aponta para a amostra e o dev para os 5 M.
#}
{% macro criar_views_landing() %}
    {% set tabelas = ['pedidos', 'itens', 'pagamentos', 'clientes', 'produtos'] %}
    {% if execute %}
        {% do run_query('create schema if not exists landing') %}
        {% for t in tabelas %}
            {% do run_query(
                "create or replace view landing." ~ t ~ " as select * from read_parquet('"
                ~ var('landing') ~ "/" ~ t ~ "/*/*.parquet', hive_partitioning = true)"
            ) %}
        {% endfor %}
    {% endif %}
{% endmacro %}
