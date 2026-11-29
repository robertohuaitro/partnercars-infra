#!/bin/bash
set -euo pipefail

MANAGER="${1:?Uso: swarm/init-manager.sh <ip-publica-del-manager>}"
LLAVE="${LLAVE:-$HOME/.ssh/labsuser.pem}"

ssh -i "$LLAVE" -o StrictHostKeyChecking=accept-new "ec2-user@$MANAGER" 'bash -s' <<'REMOTO'
set -euo pipefail
TOKEN=$(curl -s -X PUT http://169.254.169.254/latest/api/token -H "X-aws-ec2-metadata-token-ttl-seconds: 60")
IP_PRIVADA=$(curl -s -H "X-aws-ec2-metadata-token: $TOKEN" http://169.254.169.254/latest/meta-data/local-ipv4)
if [ "$(docker info --format '{{.Swarm.LocalNodeState}}')" = "active" ]; then
  echo "$(hostname) ya es manager del Swarm"
else
  docker swarm init --advertise-addr "$IP_PRIVADA"
fi
docker node ls
REMOTO
