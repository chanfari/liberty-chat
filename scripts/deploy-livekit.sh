#!/usr/bin/env bash
set -euo pipefail

if [[ $# -ne 3 ]]; then
  echo "Usage: $0 LIVEKIT_URL LIVEKIT_API_KEY LIVEKIT_API_SECRET" >&2
  exit 1
fi

LIVEKIT_URL="$1"
LIVEKIT_API_KEY="$2"
LIVEKIT_API_SECRET="$3"
PROJECT_REF="fjnvqvrsproerlywghge"

if [[ "$LIVEKIT_URL" != wss://* && "$LIVEKIT_URL" != ws://* ]]; then
  echo "LIVEKIT_URL must start with wss:// or ws://" >&2
  exit 1
fi

npx supabase@latest secrets set \
  "LIVEKIT_URL=$LIVEKIT_URL" \
  "LIVEKIT_API_KEY=$LIVEKIT_API_KEY" \
  "LIVEKIT_API_SECRET=$LIVEKIT_API_SECRET" \
  --project-ref "$PROJECT_REF"

npx supabase@latest functions deploy liberty-livekit-token \
  --project-ref "$PROJECT_REF" \
  --no-verify-jwt

echo "LiveKit voice function deployed successfully."
