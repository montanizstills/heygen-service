#!/usr/bin/env bash
# Checks a built heygen-service image: it gets healthy without an API key, runs
# as a non-root user, works on a read-only disk, and holds no .env or key.
#   scripts/check-image.sh <image>
set -euo pipefail
image=${1:?usage: check-image.sh <image>}
fail() { echo "FAILED: $1" >&2; docker logs --tail 40 "$cid" 2>&1 || true; exit 1; }

cid=$(docker run -d --read-only --tmpfs /tmp --memory 384m "$image")
trap 'docker rm -f "$cid" >/dev/null' EXIT

for _ in $(seq 1 60); do
  health=$(docker inspect -f '{{.State.Health.Status}}' "$cid")
  [ "$health" = starting ] || break
  sleep 2
done
[ "$health" = healthy ] || fail "container is $health"
echo "OK: healthy without an API key, on a read-only disk"

uid=$(docker exec "$cid" id -u)
[ "$uid" != 0 ] || fail "runs as root"
echo "OK: runs as uid $uid"

# Env values, layer commands, and files anywhere in the image or inside the jar
leaks=$({ docker inspect -f '{{json .Config.Env}}' "$image"; docker history --no-trunc --format '{{.CreatedBy}}' "$image"; } | grep -ciE 'HEYGEN_API_KEY|password|secret' || true)
files=$(docker exec -u 0 "$cid" find / -xdev -name '.env*' -not -path '/proc/*')
jar=$(docker cp "$cid:/app/app.jar" - | tar -xO | python3 -c 'import io,sys,zipfile; print("\n".join(n for n in zipfile.ZipFile(io.BytesIO(sys.stdin.buffer.read())).namelist() if ".env" in n))')
[ "$leaks" = 0 ] && [ -z "$files$jar" ] || fail "possible secrets in the image: $leaks env/history lines, files: $files $jar"
echo "OK: no .env file or key in the image"
