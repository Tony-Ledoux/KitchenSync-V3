#!/usr/bin/env bash
# Smoke-test voor recipe-service: bouwt de Docker-image en controleert de
# health-endpoint. Vereist Docker + docker compose.
set -euo pipefail
cd "$(dirname "$0")/.."
docker compose up --build -d
trap 'docker compose down -v' EXIT
for i in $(seq 1 30); do
  if curl -fsS http://localhost:8082/actuator/health >/dev/null 2>&1; then
    echo "recipe-service health OK"
    exit 0
  fi
  sleep 2
done
echo "recipe-service health niet bereikt" >&2
docker compose ps
docker compose logs
exit 1
