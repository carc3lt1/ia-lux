#!/usr/bin/env bash
# Pruebas de integración de ia-lux: ejecuta el agente REAL (lux ejecutar) contra un
# llama-server falso y una Wikipedia falsa. No necesita modelo ni internet.
#
#   LUX=/ruta/a/lux bash tests/e2e.sh        (por defecto usa `lux` del PATH)
#
# Requiere python3 y los puertos 8080 y 8081 libres.
set -uo pipefail

RAIZ="$(cd "$(dirname "$0")/.." && pwd)"
LUX="${LUX:-lux}"
TMP="$(mktemp -d)"
FALLOS=0
PASOS=0
SERVIDOR_PID=""

parar_servidor() {
  if [ -n "$SERVIDOR_PID" ]; then
    kill "$SERVIDOR_PID" 2>/dev/null
    wait "$SERVIDOR_PID" 2>/dev/null
    SERVIDOR_PID=""
  fi
}
limpiar() { parar_servidor; rm -rf "$TMP"; }
trap limpiar EXIT

ok()   { PASOS=$((PASOS + 1)); printf '  [OK] %s\n' "$1"; }
fallo() { PASOS=$((PASOS + 1)); FALLOS=$((FALLOS + 1)); printf '  [FALLO] %s\n' "$1"; }

contiene() {      # contiene "<texto>" "<patrón literal>" "<descripción>"
  if printf '%s' "$1" | grep -qF -- "$2"; then ok "$3"; else fallo "$3 (falta: $2)"; fi
}
no_contiene() {   # no_contiene "<texto>" "<patrón literal>" "<descripción>"
  if printf '%s' "$1" | grep -qF -- "$2"; then fallo "$3 (aparece: $2)"; else ok "$3"; fi
}

# Copia de prueba: Wikipedia y el timeout apuntan a los servidores falsos.
PROYECTO="$TMP/proyecto"
mkdir -p "$PROYECTO"
cp -r "$RAIZ/src" "$RAIZ/lux.toml" "$PROYECTO/"
sed -i \
  -e 's|^fijo WIKI_BASE = "https://es.wikipedia.org"|fijo WIKI_BASE = "http://127.0.0.1:8081"|' \
  -e 's|^pide red "es.wikipedia.org:443"|pide red "127.0.0.1:8081"|' \
  -e 's|^fijo TIMEOUT_IA_MS = 240000|fijo TIMEOUT_IA_MS = 1500|' \
  "$PROYECTO/src/main.lux"
for patron in 'http://127.0.0.1:8081"' 'pide red "127.0.0.1:8081"' 'TIMEOUT_IA_MS = 1500'; do
  grep -qF "$patron" "$PROYECTO/src/main.lux" || { echo "No se pudo preparar la copia de prueba ($patron)"; exit 2; }
done

arrancar() {      # arrancar <modo-ia>
  parar_servidor
  : > "$TMP/ia.jsonl"; : > "$TMP/wiki.log"
  python3 "$RAIZ/tests/servidores_falsos.py" --modo-ia "$1" --log-ia "$TMP/ia.jsonl" --log-wiki "$TMP/wiki.log" &
  SERVIDOR_PID=$!
  for _ in $(seq 1 50); do
    (echo > /dev/tcp/127.0.0.1/8081) 2>/dev/null && return 0
    sleep 0.1
  done
  echo "Los servidores falsos no arrancaron (¿puertos 8080/8081 ocupados?)"; exit 2
}

agente() {        # agente "<líneas de entrada>"   (salida del agente en stdout)
  (cd "$PROYECTO" && printf '%b' "$1" | timeout 60 "$LUX" ejecutar --manifiesto lux.toml 2>&1)
}

echo "== 1. Flujo normal, Wikipedia y comando /web"
arrancar ok
S="$(agente 'guatemala\n/web\nguatemala\nsalir\n')"
contiene "$S" "Motor Qwen3-VL listo" "chequeo de salud al arrancar"
contiene "$S" "Dato web encontrado" "usa el dato de Wikipedia"
contiene "$S" "IA > RESPUESTA[" "muestra la respuesta del modelo (antes: se caía con 'clave no encontrada')"
contiene "$S" "Guatemala es un país de América Central." "el extracto llega al prompt"
contiene "$S" "Wikipedia DESACTIVADA" "/web desactiva Wikipedia"
no_contiene "$S" "Error:" "sin errores no capturados"
[ "$(grep -c '/summary/' "$TMP/wiki.log")" = "1" ] && ok "con /web apagado no consulta Wikipedia" || fallo "con /web apagado no consulta Wikipedia"

echo "== 2. Las URL se codifican (espacios, tildes, / ? #)"
arrancar ok
agente 'historia de guatemala\nMéxico\n../../etc/passwd\na/b?c#d\nsalir\n' > /dev/null
LOG="$(cat "$TMP/wiki.log")"
contiene "$LOG" "q=historia%20de%20guatemala" "espacios -> %20 en la búsqueda"
contiene "$LOG" "q=M%C3%A9xico" "tildes -> UTF-8 percent-encoding"
contiene "$LOG" "q=..%2F..%2Fetc%2Fpasswd" "'/' del usuario no altera la ruta"
contiene "$LOG" "q=a%2Fb%3Fc%23d" "'?' y '#' del usuario no alteran la consulta"
contiene "$LOG" "/summary/Historia_de_Guatemala" "resumen del artículo encontrado"
contiene "$LOG" "/summary/M%C3%A9xico" "clave con tilde codificada una sola vez"
no_contiene "$LOG" "/summary/../" "sin recorrido de directorios"

echo "== 3. Cuerpo JSON válido con comillas, barra invertida y tildes"
arrancar ok
S="$(agente 'di "hola" y \\\\ adiós ñandú\nsalir\n')"
contiene "$S" "IA > RESPUESTA[" "el servidor aceptó el JSON (si fuera inválido respondería 400)"
no_contiene "$S" "HTTP 400" "sin error 400"

echo "== 4. Motor apagado (nadie escucha en 8080)"
arrancar ninguno
S="$(agente 'hola\nsalir\n')"
contiene "$S" "Aviso: no hay ningún motor escuchando" "aviso claro al arrancar"
contiene "$S" "IA > ⚠ no hay ningún motor escuchando" "error accionable en vez de 'Error puente (-1):'"
contiene "$S" "iniciar_motor.sh" "indica cómo arrancarlo"
no_contiene "$S" "Error:" "el programa no se cae"

echo "== 5. Motor lento (timeout)  [era el 'Error puente (-1):' vacío]"
arrancar lento
S="$(agente 'hola\nsalir\n')"
contiene "$S" "tardó más de 1 s" "mensaje de timeout explícito"
no_contiene "$S" "Error puente" "ya no existe el mensaje opaco"

echo "== 6. Motor responde HTTP 500, JSON roto y respuesta vacía (y el bucle sigue)"
arrancar http500
S="$(agente 'hola\nsalir\n')"
contiene "$S" "HTTP 500: modelo cargando" "muestra el mensaje real del servidor"
arrancar jsonroto
S="$(agente 'hola\notra\nsalir\n')"
contiene "$S" "respuesta no válida" "JSON roto no tumba el agente"
[ "$(printf '%s' "$S" | grep -c 'IA >')" = "2" ] && ok "tras el error sigue atendiendo preguntas" || fallo "tras el error sigue atendiendo preguntas"
arrancar vacio
S="$(agente 'hola\nsalir\n')"
contiene "$S" "respuesta vacía" "respuesta vacía explicada"

echo "== 7. Entrada cerrada (EOF) no gira sin fin"
arrancar ok
S="$( (cd "$PROYECTO" && timeout 30 "$LUX" ejecutar --manifiesto lux.toml < /dev/null 2>&1) )"
contiene "$S" "Entrada cerrada. Saliendo." "termina solo al cerrarse stdin"

echo "== 8. Permisos mínimos"
parar_servidor
A="$(cd "$RAIZ" && "$LUX" auditar src/main.lux 2>&1)"
contiene "$A" "puente    : no" "sin 'pide puente'"
contiene "$A" "Advertencias: ninguna" "sin advertencias del auditor"
contiene "$A" 'red     : restringido a ["es.wikipedia.org:443", "127.0.0.1:8080"]' "red limitada a Wikipedia y al motor local"

echo
if [ "$FALLOS" -eq 0 ]; then
  echo "Resultado E2E: $PASOS/$PASOS comprobaciones aprobadas"
else
  echo "Resultado E2E: $FALLOS fallo(s) de $PASOS comprobaciones"
  exit 1
fi
