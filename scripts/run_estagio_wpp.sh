#!/usr/bin/env bash
set -euo pipefail

PROJECT_DIR="/dados/Projetos/Projetos_automacao_py/whatsapp_estagio_monitor"

cd "$PROJECT_DIR"

python -m venv .venv
source .venv/bin/activate
python -m pip install -r requirements.txt
python run.py
