#!/bin/bash
set -euo pipefail

API="${API_URL:?Falta API_URL}"
CLAVE="${ADMIN_PASSWORD:?Falta ADMIN_PASSWORD}"

esperar_api() {
  for _ in $(seq 1 30); do
    if [ "$(curl -s -o /dev/null -w '%{http_code}' "$API/vehiculos")" = "200" ]; then
      return 0
    fi
    sleep 10
  done
  echo "La API no respondió en 5 minutos" >&2
  exit 1
}

crear() {
  local ruta="$1" cuerpo="$2" codigo
  codigo=$(curl -s -o /dev/null -w '%{http_code}' -X POST "$API$ruta" \
    -H "Authorization: Bearer $TOKEN" -H 'Content-Type: application/json' -d "$cuerpo")
  case "$codigo" in
    201) echo "Creado: $ruta" ;;
    409) echo "Ya existía: $ruta" ;;
    *) echo "Error $codigo al crear $ruta" >&2; exit 1 ;;
  esac
}

esperar_api

CUERPO_LOGIN=$(python3 -c 'import json,sys; print(json.dumps({"username": "admin", "password": sys.argv[1]}))' "$CLAVE")
TOKEN=$(curl -sf -X POST "$API/login" -H 'Content-Type: application/json' -d "$CUERPO_LOGIN" \
  | python3 -c 'import json,sys; print(json.load(sys.stdin)["token"])')

crear /plantillas '{"codigo":"SOLICITUD_EVALUADA","asunto":"Tu solicitud {{idSolicitud}} fue evaluada","cuerpo":"Hola {{nombreCliente}}, tu solicitud {{idSolicitud}} quedó {{estado}}.","activa":true}'
crear /entidades-financieras '{"nombre":"Banco Santander","tasaAnual":13.9,"plazoMaximoMeses":60}'
crear /marcas '{"nombre":"Toyota","paisOrigen":"Japón","logoUrl":"https://cdn.partnercars.cl/marcas/toyota.png"}'

MARCA=$(curl -sf "$API/marcas" \
  | python3 -c 'import json,sys; print(next(m["id"] for m in json.load(sys.stdin) if m["nombre"] == "Toyota"))')
CANTIDAD=$(curl -sf "$API/vehiculos?marcaId=$MARCA" | python3 -c 'import json,sys; print(len(json.load(sys.stdin)))')

if [ "$CANTIDAD" = "0" ]; then
  crear /vehiculos "{\"marcaId\":$MARCA,\"modelo\":\"Corolla\",\"version\":\"1.8 XEI Híbrido\",\"anio\":2022,\"precio\":17990000,\"kilometraje\":32000,\"transmision\":\"Automática\",\"combustible\":\"Híbrido\",\"descripcion\":\"Único dueño, mantenciones en concesionario\"}"
  crear /vehiculos "{\"marcaId\":$MARCA,\"modelo\":\"Yaris\",\"version\":\"1.5 GLI\",\"anio\":2021,\"precio\":11490000,\"kilometraje\":45000,\"transmision\":\"Manual\",\"combustible\":\"Bencina\",\"descripcion\":\"Ideal para la ciudad\"}"
else
  echo "Ya existían $CANTIDAD vehículos de Toyota"
fi

echo "Datos iniciales listos"
