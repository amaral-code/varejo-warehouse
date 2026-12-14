SHELL := /bin/bash
PEDIDOS ?= 5000000
export DBT_PROFILES_DIR := $(CURDIR)

.PHONY: setup dados dados-ci build test lint docs backfill limpar

setup:        ## instala dbt-duckdb, sqlfluff
	pip install -r requirements.txt

dados:        ## gera a landing zone (padrão: 5 M pedidos; `make dados PEDIDOS=50000` para testar)
	python gerador/gerar.py --pedidos $(PEDIDOS) --saida data/landing

limpar:       ## apaga o warehouse local
	rm -f warehouse.duckdb warehouse.duckdb.wal
