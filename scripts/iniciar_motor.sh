#!/usr/bin/env bash
# Arranca llama-server (llama.cpp) con Qwen3-VL-4B para ia-lux.
# Déjalo corriendo en una sesión de Termux y ejecuta el agente en otra:
#     lux ejecutar --manifiesto lux.toml
#
# Variables opcionales:  MODELO=/ruta/modelo.gguf  HILOS=6  CONTEXTO=2048
# (el puerto 8080 es fijo: es el único destino local que el agente tiene permitido)
set -euo pipefail

RAIZ="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
MODELO="${MODELO:-$RAIZ/modelos/Qwen3-VL-4B-Instruct-Q4_K_M.gguf}"
HILOS="${HILOS:-6}"
CONTEXTO="${CONTEXTO:-2048}"

if ! command -v llama-server >/dev/null 2>&1; then
  echo "No encuentro 'llama-server'. En Termux: pkg install llama-cpp" >&2
  exit 1
fi

if [ ! -f "$MODELO" ]; then
  echo "No encuentro el modelo: $MODELO" >&2
  echo "Colócalo ahí o indica otro con: MODELO=/ruta/modelo.gguf bash scripts/iniciar_motor.sh" >&2
  exit 1
fi

if (echo > /dev/tcp/127.0.0.1/8080) 2>/dev/null; then
  echo "Ya hay algo escuchando en 127.0.0.1:8080 (¿otro llama-server?). No se inicia otro." >&2
  exit 1
fi

echo "Iniciando llama-server en 127.0.0.1:8080 (modelo: $(basename "$MODELO"), hilos: $HILOS, contexto: $CONTEXTO)"
echo "Espera a ver 'server is listening' antes de preguntar; mientras carga, el agente avisará que está cargando."

# --no-mmap: carga el modelo entero en RAM (evita la saturación gráfica en Android/Termux).
exec llama-server -m "$MODELO" \
  --host 127.0.0.1 --port 8080 \
  --no-warmup --no-mmap -fa on -t "$HILOS" -c "$CONTEXTO"
