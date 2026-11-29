#!/bin/bash
set -euo pipefail

MANAGER="${1:?Uso: swarm/unir-nodo.sh <ip-publica-del-manager> <ip-privada-del-nodo> [worker|manager]}"
NODO="${2:?Falta la IP privada del nodo}"
ROL="${3:-worker}"
LLAVE="${LLAVE:-$HOME/.ssh/labsuser.pem}"

case "$ROL" in
  worker | manager) ;;
  *) echo "El rol debe ser worker o manager" >&2; exit 1 ;;
esac

al_manager() {
  ssh -i "$LLAVE" -o StrictHostKeyChecking=accept-new "ec2-user@$MANAGER" "$@"
}

al_nodo() {
  ssh -i "$LLAVE" -o StrictHostKeyChecking=accept-new \
    -o "ProxyCommand=ssh -i $LLAVE -o StrictHostKeyChecking=accept-new -W %h:%p ec2-user@$MANAGER" \
    "ec2-user@$NODO" "$@"
}

TOKEN_SWARM=$(al_manager "docker swarm join-token -q $ROL")
IP_MANAGER=$(al_manager "docker info --format '{{.Swarm.NodeAddr}}'")

al_nodo 'bash -s' <<REMOTO
set -euo pipefail
if [ "\$(docker info --format '{{.Swarm.LocalNodeState}}')" = "active" ]; then
  echo "\$(hostname) ya es parte del Swarm"
else
  docker swarm join --token $TOKEN_SWARM $IP_MANAGER:2377
fi
REMOTO

al_manager "docker node ls"
