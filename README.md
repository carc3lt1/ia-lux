# ia-lux

Agente híbrido de IA local + acceso controlado a Internet escrito en **Lux v5.0.0** (WebAssembly) y conectado a **Qwen3-VL-4B** mediante `llama.cpp`.

## Arquitectura
- **Motor neuronal (`llama-server`):** Inferencia local de `Qwen3-VL-4B (Q4_K_M)` optimizada en CPU ARM con `--no-mmap` para evitar saturación gráfica en Android/Termux.
- **Agente y Sandbox (`src/main.lux`):** Binario WebAssembly compilado con Lux (`< 32 MB` de RAM) con lista blanca estricta de red (`127.0.0.1:8080` y `es.wikipedia.org:443`) y arena de memoria determinística (`memoria_marca` / `memoria_restaurar`).

## Uso rápido
```bash
lux auditar src/main.lux
lux construir --verificar
lux ejecutar --manifiesto lux.toml
```
