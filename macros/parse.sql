{#
  Conversões da origem. Cada uma devolve NULL quando o texto não é interpretável,
  nunca um erro: o staging decide o que fazer com o NULL (quarentena ou teste).
#}

{# 'R$ 1.234,56' | '1234,56' | '1234.56' -> 1234.56 (DECIMAL 14,2) #}
{% macro parse_valor_brl(col) -%}
    try_cast(
        case
            when {{ col }} like '%,%'
                then replace(replace(regexp_replace(trim({{ col }}), '^R\$\s*', ''), '.', ''), ',', '.')
            else regexp_replace(trim({{ col }}), '^R\$\s*', '')
        end as decimal(14, 2)
    )
{%- endmacro %}

{# '2024-05-28 04:27:00-03' (ISO com fuso) | '28/05/2024 04:27' (canal legado, horário de SP) -> timestamptz #}
{% macro parse_ts_origem(col) -%}
    coalesce(
        try_cast({{ col }} as timestamptz),
        try_strptime({{ col }} || ' -03', '%d/%m/%Y %H:%M %z')::timestamptz
    )
{%- endmacro %}

{# '  Texto  ' | '' -> 'texto' | NULL #}
{% macro texto_normalizado(col) -%}
    nullif(lower(trim({{ col }})), '')
{%- endmacro %}
