#!/usr/bin/env sh
# send-discord-image.sh — upload an image file to a Discord channel/thread.
#
# Usage:
#   send-discord-image.sh <channel_or_thread_id> <image_path> [caption]
#
# Auth: reads DISCORD_FILE_BOT_TOKEN, falling back to DISCORD_BOT_TOKEN.
#       OpenAB passes DISCORD_FILE_BOT_TOKEN to the agent via [agent].env.
#
# The token value is never printed. Exits non-zero on any failure.

set -eu

TARGET_ID="${1:-}"
IMAGE_PATH="${2:-}"
CAPTION="${3:-}"

if [ -z "$TARGET_ID" ] || [ -z "$IMAGE_PATH" ]; then
  echo "usage: send-discord-image.sh <channel_or_thread_id> <image_path> [caption]" >&2
  exit 2
fi

TOKEN="${DISCORD_FILE_BOT_TOKEN:-${DISCORD_BOT_TOKEN:-}}"
if [ -z "$TOKEN" ]; then
  echo "ERROR: no Discord token in env (DISCORD_FILE_BOT_TOKEN / DISCORD_BOT_TOKEN)" >&2
  exit 1
fi

if [ ! -f "$IMAGE_PATH" ]; then
  echo "ERROR: image not found: $IMAGE_PATH" >&2
  exit 1
fi

RESP_BODY="$(mktemp)"
trap 'rm -f "$RESP_BODY"' EXIT

# Upload via multipart/form-data. Authorization header is passed inline so the
# token never lands in the process list or the log.
HTTP_CODE="$(
  curl -s -o "$RESP_BODY" -w '%{http_code}' \
    -X POST "https://discord.com/api/v10/channels/${TARGET_ID}/messages" \
    -H "Authorization: Bot ${TOKEN}" \
    -F "content=${CAPTION}" \
    -F "files[0]=@${IMAGE_PATH}"
)"

case "$HTTP_CODE" in
  200|201)
    echo "OK: uploaded ${IMAGE_PATH} to Discord channel ${TARGET_ID} (HTTP ${HTTP_CODE})"
    ;;
  *)
    echo "ERROR: Discord upload failed (HTTP ${HTTP_CODE})" >&2
    echo "--- response body ---" >&2
    cat "$RESP_BODY" >&2
    echo >&2
    exit 1
    ;;
esac
