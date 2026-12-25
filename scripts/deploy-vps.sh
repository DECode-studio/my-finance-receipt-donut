#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(cd "${SCRIPT_DIR}/.." && pwd)"
CONTAINER_NAME="${CONTAINER_NAME:-my-finance-receipt-donut}"
IMAGE_NAME="${IMAGE_NAME:-my-finance-receipt-donut:latest}"
APP_PORT="${APP_PORT:-7860}"
CACHE_VOLUME="${CACHE_VOLUME:-my-finance-receipt-donut-hf-cache}"

cd "$PROJECT_DIR"
echo "📂 Project directory: $PROJECT_DIR"

if [ ! -f .env ]; then
  echo "❌ File .env tidak ditemukan di $PROJECT_DIR."
  echo "   Buat dulu dengan: cp .env.example .env && nano .env"
  exit 1
fi

DOCKER_BIN="docker"
if ! docker ps >/dev/null 2>&1; then
  if sudo -n docker ps >/dev/null 2>&1; then
    DOCKER_BIN="sudo docker"
  else
    echo "⚠️ Menggunakan sudo docker..."
    DOCKER_BIN="sudo docker"
  fi
fi

echo "🧹 1. Membersihkan build cache Docker lama..."
$DOCKER_BIN builder prune -f >/dev/null 2>&1 || true

echo "🐳 2. Build image $IMAGE_NAME..."
$DOCKER_BIN build -t "$IMAGE_NAME" .
$DOCKER_BIN image prune -f >/dev/null 2>&1 || true

echo "♻️  3. Restart container $CONTAINER_NAME..."
$DOCKER_BIN rm -f "$CONTAINER_NAME" >/dev/null 2>&1 || true

$DOCKER_BIN run -d \
  --name "$CONTAINER_NAME" \
  --restart unless-stopped \
  -p "${APP_PORT}:7860" \
  -v "${CACHE_VOLUME}:/tmp/hf_cache" \
  --env-file .env \
  "$IMAGE_NAME"

echo "📊 4. Status container:"
$DOCKER_BIN ps --filter "name=^/${CONTAINER_NAME}$"

echo ""
echo "🩺 5. Menunggu API healthy di http://127.0.0.1:${APP_PORT}/health ..."
echo "   (Unduhan awal model Donut ~800MB-1GB bisa memakan beberapa menit)"
echo "   Tekan Ctrl+C kapan saja untuk keluar dari monitoring (container tetap berjalan)."
echo ""

for attempt in $(seq 1 180); do
  if ! $DOCKER_BIN ps --filter "name=^/${CONTAINER_NAME}$" --filter "status=running" -q | grep -q .; then
    echo "❌ Container berhenti mendadak! Log terakhir:"
    $DOCKER_BIN logs --tail 80 "$CONTAINER_NAME" || true
    exit 1
  fi

  HEALTH_STATUS=$(curl -fsS "http://127.0.0.1:${APP_PORT}/health" 2>/dev/null || true)
  if printf '%s' "$HEALTH_STATUS" | grep -Eq '"status"[[:space:]]*:[[:space:]]*"ok"'; then
    echo "✅ API sudah healthy! Response: $HEALTH_STATUS"
    exit 0
  fi

  printf "\r⏳ Menunggu model selesai dimuat... (%ds)" "$((attempt * 2))"
  sleep 2
done

echo ""
echo "⚠️ Timeout menunggu /health. Cek log live dengan:"
echo "   $DOCKER_BIN logs -f $CONTAINER_NAME"
exit 1
