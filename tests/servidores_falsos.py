#!/usr/bin/env python3
"""Servidores falsos para probar ia-lux sin modelo ni internet.

  - llama-server falso en 127.0.0.1:8080 (GET /health, POST /v1/chat/completions)
  - Wikipedia falsa en 127.0.0.1:8081 (búsqueda + resumen, mismo formato JSON que la real)

Uso:
  python3 tests/servidores_falsos.py --modo-ia ok --log-ia ia.jsonl --log-wiki wiki.log
Modos de --modo-ia: ok | lento | http500 | jsonroto | vacio | ninguno (no levanta el motor)
Cada petición recibida se registra: la línea de petición cruda en --log-wiki y el
cuerpo JSON en --log-ia, para poder comprobar QUÉ envía ia-lux, no solo qué muestra.
"""
import argparse
import json
import threading
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import parse_qs, unquote, urlsplit

ARTICULOS = {
    "Guatemala": "Guatemala es un país de América Central.",
    "Historia_de_Guatemala": "La historia de Guatemala abarca más de tres mil años.",
    "México": "México es un país de América del Norte.",
}


def responder(h, codigo, cuerpo, crudo=None):
    datos = crudo if crudo is not None else json.dumps(cuerpo, ensure_ascii=False).encode()
    h.send_response(codigo)
    h.send_header("Content-Type", "application/json; charset=utf-8")
    h.send_header("Content-Length", str(len(datos)))
    h.end_headers()
    h.wfile.write(datos)


def crear_ia(modo, log):
    class IA(BaseHTTPRequestHandler):
        def log_message(self, *a):
            pass

        def do_GET(self):
            if self.path == "/health":
                return responder(self, 200, {"status": "ok"})
            responder(self, 404, {"error": {"message": "no existe"}})

        def do_POST(self):
            n = int(self.headers.get("Content-Length", "0"))
            cuerpo = self.rfile.read(n).decode("utf-8", "replace")
            with open(log, "a", encoding="utf-8") as f:
                f.write(json.dumps({"path": self.path, "body": cuerpo}, ensure_ascii=False) + "\n")
            if modo == "lento":
                time.sleep(60)
            if modo == "http500":
                return responder(self, 500, {"error": {"message": "modelo cargando", "code": 500}})
            if modo == "jsonroto":
                return responder(self, 200, None, crudo=b"<html>no es json</html>")
            if modo == "vacio":
                return responder(self, 200, {"choices": [{"message": {"role": "assistant", "content": ""}}]})
            try:
                ultimo = json.loads(cuerpo)["messages"][-1]["content"]
            except Exception as e:
                return responder(self, 400, {"error": {"message": "JSON inválido: %s" % e}})
            eco = ultimo[:300].replace("\n", " ")
            responder(self, 200, {"choices": [{"message": {"role": "assistant", "content": "RESPUESTA[%s]" % eco}}]})

    return IA


def crear_wiki(log):
    class Wiki(BaseHTTPRequestHandler):
        def log_message(self, *a):
            pass

        def do_GET(self):
            with open(log, "a", encoding="utf-8") as f:
                f.write(self.requestline.split(" ")[1] + "\n")
            partes = urlsplit(self.path)
            if partes.path == "/w/rest.php/v1/search/page":
                q = unquote(parse_qs(partes.query).get("q", [""])[0]).lower()
                clave = None
                if "historia de guatemala" in q:
                    clave = "Historia_de_Guatemala"
                elif "guatemala" in q:
                    clave = "Guatemala"
                elif "méxico" in q:
                    clave = "México"
                paginas = [{"id": 1, "key": clave, "title": clave.replace("_", " ")}] if clave else []
                return responder(self, 200, {"pages": paginas})
            if partes.path.startswith("/api/rest_v1/page/summary/"):
                clave = unquote(partes.path[len("/api/rest_v1/page/summary/"):])
                if clave in ARTICULOS:
                    return responder(self, 200, {"type": "standard", "title": clave, "extract": ARTICULOS[clave]})
            responder(self, 404, {"type": "https://mediawiki.org/wiki/HyperSwitch/errors/not_found"})

    return Wiki


def servir(puerto, handler):
    srv = ThreadingHTTPServer(("127.0.0.1", puerto), handler)
    srv.daemon_threads = True
    threading.Thread(target=srv.serve_forever, daemon=True).start()


if __name__ == "__main__":
    ap = argparse.ArgumentParser()
    ap.add_argument("--modo-ia", default="ok")
    ap.add_argument("--log-ia", default="/dev/null")
    ap.add_argument("--log-wiki", default="/dev/null")
    a = ap.parse_args()
    servir(8081, crear_wiki(a.log_wiki))
    if a.modo_ia != "ninguno":
        servir(8080, crear_ia(a.modo_ia, a.log_ia))
    while True:
        time.sleep(3600)
