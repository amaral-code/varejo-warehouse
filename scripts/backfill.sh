#!/usr/bin/env bash
# Reconstrói o warehouse "andando no tempo": a cada fim de mês faz o que a produção faria
# naquele dia (views da carga -> snapshot -> marts incrementais). É assim que o SCD2 ganha
# histórico e o fato incremental é exercitado com dados que chegam atrasados.
#   ./scripts/backfill.sh                     # 2024-01-31 .. 2025-12-31, mensal
#   ./scripts/backfill.sh 2024-01-31 2024-03-31
set -euo pipefail
cd "$(dirname "$0")/.."
export DBT_PROFILES_DIR="${DBT_PROFILES_DIR:-$PWD}"
inicio=${1:-2024-01-31}; fim=${2:-2025-12-31}
d=$inicio
while [[ ! "$d" > "$fim" ]]; do
    v="{carga_ate: '$d'}"
    t0=$(date +%s)
    dbt run -q --select staging intermediate --vars "$v"
    dbt snapshot -q --vars "$v"
    dbt run -q --select marts quarentena --vars "$v"
    echo "carga até $d: $(( $(date +%s) - t0 ))s"
    d=$(date -d "$(date -d "$d +1 day" +%Y-%m-01) +1 month -1 day" +%F)   # próximo fim de mês
done
