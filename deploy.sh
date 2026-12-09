#!/usr/bin/env bash
set -euo pipefail

IMAGE_TAG="${1:?Usage: deploy.sh <image_tag>}"
APP_NAME="zd_api"
NGINX_CONF="/etc/nginx/conf.d/zero_downtime_api.conf"

CURRENT_PORT=$(grep -oE '127\.0\.0\.1:(8001|8002)' "$NGINX_CONF" 2>/dev/null | head -n1 | cut -d':' -f2 || true)

if [ "$CURRENT_PORT" = "8001" ]; then
  TARGET_SLOT="green"
  TARGET_PORT="8002"
  OLD_SLOT="blue"
else
  TARGET_SLOT="blue"
  TARGET_PORT="8001"
  OLD_SLOT="green"
fi

NEW_CONTAINER="${APP_NAME}_${TARGET_SLOT}"
OLD_CONTAINER="${APP_NAME}_${OLD_SLOT}"

docker pull "$IMAGE_TAG" || true
docker rm -f "$NEW_CONTAINER" >/dev/null 2>&1 || true

docker run -d \
  --name "$NEW_CONTAINER" \
  --restart unless-stopped \
  -e APP_VERSION="$IMAGE_TAG" \
  -e APP_SLOT="$TARGET_SLOT" \
  -p "127.0.0.1:${TARGET_PORT}:8000" \
  "$IMAGE_TAG"

HEALTHY=0
for i in $(seq 1 15); do
  if curl -fsS "http://127.0.0.1:${TARGET_PORT}/health" >/dev/null 2>&1; then
    HEALTHY=1
    break
  fi
  sleep 2
done

if [ "$HEALTHY" -ne 1 ]; then
  echo "Health check failed for $NEW_CONTAINER — rolling back"
  docker logs "$NEW_CONTAINER" || true
  docker rm -f "$NEW_CONTAINER" >/dev/null 2>&1 || true
  exit 1
fi

tee "$NGINX_CONF" >/dev/null <<NGINXEOF
upstream api_backend {
    server 127.0.0.1:${TARGET_PORT};
}

server {
    listen 80;
    server_name _;

    location / {
        proxy_pass http://api_backend;
        proxy_http_version 1.1;
        proxy_set_header Host \$host;
        proxy_set_header X-Real-IP \$remote_addr;
        proxy_set_header X-Forwarded-For \$proxy_add_x_forwarded_for;
        proxy_set_header Connection "";
    }
}
NGINXEOF

nginx -t
systemctl reload nginx

docker rm -f "$OLD_CONTAINER" >/dev/null 2>&1 || true
echo "Live now on ${NEW_CONTAINER} (port ${TARGET_PORT})"
