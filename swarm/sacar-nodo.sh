#!/bin/bash
set -euo pipefail

MANAGER="${1:?Uso: swarm/sacar-nodo.sh <ip-publica-del-manager> <nombre-del-nodo> <ip-privada-del-nodo>}"
NOMBRE="${2:?Falta el nombre del nodo, como lo muestra docker node ls}"
NODO="${3:?Falta la IP privada del nodo}"
LLAVE="${LLAVE:-$HOME/.ssh/labsuser.pem}"

al_manager() {
  ssh -i "$LLAVE" -o StrictHostKeyChecking=accept-new "ec2-user@$MANAGER" "$@"
}

al_nodo() {
  ssh -i "$LLAVE" -o StrictHostKeyChecking=accept-new \
    -o "ProxyCommand=ssh -i $LLAVE -o StrictHostKeyChecking=accept-new -W %h:%p ec2-user@$MANAGER" \
    "ec2-user@$NODO" "$@"
}

if [ "$(al_manager "docker node inspect $NOMBRE --format '{{.Spec.Role}}'")" = "manager" ]; then
  al_manager "docker node demote $NOMBRE"
fi

al_manager "docker node update --availability drain $NOMBRE"
echo "Esperando que Swarm mueva las tareas de $NOMBRE a los otros nodos..."
for _ in $(seq 1 24); do
  pendientes=$(al_manager "docker node ps $NOMBRE --filter desired-state=running -q | wc -l")
  [ "$pendientes" -eq 0 ] && break
  sleep 5
done

al_nodo "docker swarm leave"
for _ in $(seq 1 12); do
  al_manager "docker node rm $NOMBRE" && break
  sleep 5
done

al_manager "docker node ls"
