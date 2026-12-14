SHELL := /bin/bash
PEDIDOS ?= 5000000
CARGA_ATE ?= 2025-12-31
export DBT_PROFILES_DIR := $(CURDIR)
VARS = --vars "{carga_ate: '$(CARGA_ATE)'}"

.PHONY: help setup dados build test lint docs backfill verificar limpar

help:         ## lista os alvos
	@grep -E '^[a-z-]+:.*##' $(MAKEFILE_LIST) | sed 's/:.*##/\t/'

setup:        ## instala dbt-duckdb, sqlfluff e ruff
	pip install -r requirements.txt

dados:        ## gera a landing zone (padrão: 5 M pedidos; `make dados PEDIDOS=50000` para testar)
	python gerador/gerar.py --pedidos $(PEDIDOS) --saida data/landing

build:        ## uma carga completa até CARGA_ATE (snapshots + modelos + testes)
	dbt build $(VARS)

test:         ## só os testes (genéricos, singulares e unit tests)
	dbt test $(VARS)

lint:         ## sqlfluff nos modelos e ruff no gerador
	sqlfluff lint models snapshots
	ruff check gerador scripts

docs:         ## gera o site do dbt docs em target/
	dbt docs generate $(VARS)

backfill:     ## reconstrói andando mês a mês (dá histórico ao SCD2 e exercita o incremental)
	./scripts/backfill.sh

verificar:    ## incremental == full-refresh depois do backfill
	./scripts/verificar_incremental.sh $(CARGA_ATE)

limpar:       ## apaga o warehouse local
	rm -f warehouse.duckdb warehouse.duckdb.wal
