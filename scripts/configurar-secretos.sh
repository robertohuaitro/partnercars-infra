#!/bin/bash
set -euo pipefail

CUENTA="${CUENTA_GITHUB:-robertohuaitro}"
LLAVE="${LLAVE:-$HOME/.ssh/labsuser.pem}"
SERVICIOS=(auth-service catalogo-service financiamiento-service contenido-service notificaciones-service)
INFRA=partnercars-infra
EVALUADOR=partnercars-evaluador

secreto() {
  gh secret set "$2" --repo "$CUENTA/$1"
}

credencial() {
  python3 -I -c 'import configparser, os, sys
c = configparser.ConfigParser()
c.read(os.path.expanduser("~/.aws/credentials"))
print(c["default"][sys.argv[1]].strip(), end="")' "$1"
}

credenciales_aws() {
  if [ ! -s "$HOME/.aws/credentials" ]; then
    echo "Falta ~/.aws/credentials: copia ahí el bloque de AWS Details > AWS CLI" >&2
    exit 1
  fi
  for repo in "${SERVICIOS[@]}" "$INFRA" "$EVALUADOR"; do
    credencial aws_access_key_id | secreto "$repo" AWS_ACCESS_KEY_ID
    credencial aws_secret_access_key | secreto "$repo" AWS_SECRET_ACCESS_KEY
    credencial aws_session_token | secreto "$repo" AWS_SESSION_TOKEN
  done
  echo "Credenciales de la sesión del lab cargadas en los 7 repos"
}

mi_ip() {
  local ip
  ip="$(curl -s https://checkip.amazonaws.com | tr -d '\n')/32"
  gh variable set MI_IP --repo "$CUENTA/$INFRA" --body "$ip"
  echo "MI_IP = $ip"
}

api_url() {
  local url="${1:?Uso: scripts/configurar-secretos.sh api <ApiUrl>}"
  gh variable set API_URL --repo "$CUENTA/$EVALUADOR" --body "$url"
  echo "API_URL = $url"
}

inicial() {
  local nombre clave
  for repo in "${SERVICIOS[@]}" "$INFRA"; do
    secreto "$repo" SWARM_SSH_KEY < "$LLAVE"
  done
  for nombre in ORIGIN_SECRET MYSQL_ROOT_PASSWORD AUTH_DB_PASSWORD CATALOGO_DB_PASSWORD \
    FINANCIAMIENTO_DB_PASSWORD CONTENIDO_DB_PASSWORD NOTIFICACIONES_DB_PASSWORD; do
    openssl rand -hex 24 | tr -d '\n' | secreto "$INFRA" "$nombre"
  done
  openssl rand -hex 32 | tr -d '\n' | secreto "$INFRA" JWT_SECRET
  read -r -s -p "Clave del usuario admin en AWS (distinta de la de desarrollo): " clave
  echo
  printf '%s' "$clave" | secreto "$INFRA" ADMIN_PASSWORD
  printf '%s' "$clave" | secreto "$EVALUADOR" ADMIN_PASSWORD
  echo "Secretos permanentes cargados"
  mi_ip
}

case "${1:-sesion}" in
  sesion) credenciales_aws ;;
  inicial) inicial; credenciales_aws ;;
  ip) mi_ip ;;
  api) api_url "${2:-}" ;;
  *) echo "Uso: scripts/configurar-secretos.sh [sesion|inicial|ip|api <ApiUrl>]" >&2; exit 1 ;;
esac
