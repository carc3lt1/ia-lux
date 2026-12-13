#!/data/data/com.termux/files/usr/bin/bash
MODELO="$HOME/proyectos/ia-lux/modelos/Qwen3-VL-4B-Instruct-Q4_K_M.gguf"
MMPROJ="$HOME/proyectos/ia-lux/modelos/mmproj-F16.gguf"

llama-server -m "$MODELO" --mmproj "$MMPROJ" \
  --host 127.0.0.1 --port 8080 \
  --no-mmap -t 6 -c 2048
