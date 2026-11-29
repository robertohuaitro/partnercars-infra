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

credenciales_aws() {
  for repo in "${SERVICIOS[@]}" "$INFRA" "$EVALUADOR"; do
    aws configure get aws_access_key_id | tr -d '\n' | secreto "$repo" AWS_ACCESS_KEY_ID
    aws configure get aws_secret_access_key | tr -d '\n' | secreto "$repo" AWS_SECRET_ACCESS_KEY
    aws configure get aws_session_token | tr -d '\n' | secreto "$repo" AWS_SESSION_TOKEN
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
  local url
  url=$(aws cloudformation describe-stacks --stack-name partnercars-api \
    --query "Stacks[0].Outputs[?OutputKey=='ApiUrl'].OutputValue" --output text)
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
  api) api_url ;;
  *) echo "Uso: scripts/configurar-secretos.sh [sesion|inicial|ip|api]" >&2; exit 1 ;;
esac
