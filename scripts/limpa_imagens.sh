#!/bin/bash

PASTA="$HOME/Imagens"

if [ ! -d "$PASTA" ]; then
  echo "Pasta não encontrada: $PASTA"
  exit 1
fi

echo "Conteúdo que será apagado de: $PASTA"
ls -A "$PASTA"

read -p "Tem certeza que deseja excluir tudo? [s/N] " CONFIRMA

if [[ "$CONFIRMA" =~ ^[sS]$ ]]; then
  rm -rf -- "$PASTA"/*
  rm -rf -- "$PASTA"/.[!.]* "$PASTA"/..?* 2>/dev/null
  echo "Conteúdo apagado com sucesso."
else
  echo "Operação cancelada."
fi
