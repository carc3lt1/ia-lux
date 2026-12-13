# ia-lux

Agente de IA local con acceso controlado a Wikipedia, escrito en **Lux v5.0.1** (WebAssembly) y conectado a **Qwen3-VL-4B** mediante `llama.cpp`. Pensado para correr en Termux (Android).

## Cómo funciona

1. Escribes un tema o pregunta.
2. El agente busca el artículo más relevante en `es.wikipedia.org` y trae su resumen (si falla, intenta el título tal cual).
3. Se lo pasa a Qwen3-VL (vía `llama-server`) para que responda en 2 frases en español.

## Arquitectura y seguridad

| Pieza | Qué hace |
|---|---|
| `llama-server` (`scripts/iniciar_motor.sh`) | Inferencia local de `Qwen3-VL-4B (Q4_K_M)` en CPU ARM, con `--no-mmap`. |
| `src/main.lux` | Agente: teclado, Wikipedia y motor local. Solo E/S. |
| `src/nucleo.lux` | Lógica pura con pruebas: codificación de URL, JSON, interpretación de errores. |

**Permisos reales** (`lux auditar src/main.lux`): `consola`, `teclado` y red **únicamente** a `es.wikipedia.org:443` y `127.0.0.1:8080`. No usa `pide puente`: el modelo se consulta con `http_peticion` dentro del sandbox de red de Lux, sin lanzar `curl` ni ningún proceso externo. (Hasta v0.1.0 sí usaba `pide puente` sin lista blanca, que Lux marca como *LIBRE*: permitía ejecutar cualquier binario del sistema.)

## Uso

```bash
# Sesión 1 de Termux: el motor (déjalo abierto hasta ver "server is listening")
bash scripts/iniciar_motor.sh

# Sesión 2: el agente
lux ejecutar --manifiesto lux.toml
```

Comandos dentro del agente: `/ayuda`, `/web` (activa o desactiva Wikipedia), `salir`.

El modelo va en `modelos/Qwen3-VL-4B-Instruct-Q4_K_M.gguf` (o indica otro con `MODELO=/ruta.gguf`).

## Solución de problemas

| Mensaje | Causa y solución |
|---|---|
| `⚠ no hay ningún motor escuchando en 127.0.0.1:8080` | `llama-server` no está corriendo: `bash scripts/iniciar_motor.sh` en otra sesión. |
| `⚠ el motor aún está cargando el modelo` | Espera a que `llama-server` termine de cargar y repite. |
| `⚠ el modelo tardó más de 240 s …` | El móvil está al límite de RAM/CPU. Cierra otras apps, haz una pregunta más corta o baja `MAX_TOKENS` / sube `TIMEOUT_IA_MS` en `src/main.lux`. |
| `⚠ el motor respondió HTTP …` | Se muestra el mensaje real de `llama-server`. |

> **Histórico:** en v0.1.0 el síntoma `IA > Error puente (-1):` (con el error vacío) significaba que el `curl` lanzado por el puente superó el timeout y fue terminado. Además, `json_ruta` usaba `choices[0]…`, una sintaxis que Lux no admite (`choices.0…`), así que ninguna respuesta del modelo llegaba a mostrarse.

## Pruebas

```bash
lux probar src/nucleo.lux        # 9 pruebas unitarias del núcleo puro
lux auditar src/main.lux         # debe decir "puente : no" y "Advertencias: ninguna"
lux construir --verificar        # verifica la construcción con el manifiesto
bash tests/e2e.sh                # 30 comprobaciones E2E (necesita python3 y los puertos 8080/8081 libres)
```

`tests/e2e.sh` ejecuta el agente real contra un `llama-server` falso y una Wikipedia falsa (`tests/servidores_falsos.py`): flujo normal, codificación de URL, motor apagado, timeout, HTTP 500, JSON roto, respuesta vacía, entrada cerrada y permisos. El CI (`.github/workflows/ci.yml`) lo corre en cada *push* con el binario de Lux verificado por SHA-256.

## Límites conocidos

- Las URL de Wikipedia se codifican byte a byte (UTF-8); la consulta se recorta a 120 bytes y el contexto a 1200 para caber en `-c 2048`.
- La respuesta del modelo no se transmite en *streaming*: en el móvil puede tardar decenas de segundos hasta aparecer.
- El texto de Wikipedia se inserta en el *prompt*; el modelo no tiene herramientas ni acceso a archivos, así que un texto malicioso solo podría influir en lo que escribe, no ejecutar nada.
