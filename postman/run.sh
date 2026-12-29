#!/usr/bin/env bash
# Run the heygen-service Postman tests with Newman (SWM-191).
#
#   postman/run.sh offline                # the service on a mock HeyGen; what every PR runs
#   postman/run.sh live                   # the real HeyGen, free checks only
#   postman/run.sh live --spend-credits   # also the create calls, which cost credits
#
# offline needs Java, Maven, Python 3, jq and Node. No HeyGen key, no credits.
# live needs jq, Node and HEYGEN_API_KEY, from the environment, else from .env,
# else it asks (hidden).
#
# Exit codes: 0 all checks passed; 1 a check failed; 2 not ready to run.
# Runs on macOS's bash 3.2 too.
set -uo pipefail
cd "$(dirname "$0")/.." || exit 2

NEWMAN_VERSION=6.2.3
COLLECTION=postman/heygen-service.postman_collection.json
OFFLINE="Offline: service on a mock HeyGen"
FREE="Live: free checks"
SPEND="Live: create calls (spend credits)"
stop() { echo "postman: $*" >&2; exit 2; }

mode="${1:-}" spend=false
case "$mode:${2:-}" in
  offline:|live:) ;;
  live:--spend-credits) spend=true ;;
  *) echo "usage: postman/run.sh offline | live [--spend-credits]" >&2; exit 2 ;;
esac
for tool in jq npx; do command -v "$tool" >/dev/null || stop "$tool is not installed."; done

# Two things that must stay true whoever edits the collection: the free folder
# can't create anything, and no committed environment holds a secret.
jq -e --arg f "$FREE" '[.item[] | select(.name == $f) | .item[].request.method] | length > 0 and all(. == "GET")' \
  "$COLLECTION" >/dev/null || stop "\"$FREE\" must hold GET requests only."
jq -es 'all(.[].values[] | select(.type == "secret"); .value == "")' \
  postman/environments/*.json >/dev/null || stop "a committed environment holds a secret value."

umask 077
work="$(mktemp -d)" || stop "could not make a temp folder."
pids=""
# shellcheck disable=SC2086  # a list of process ids
cleanup() { [ -z "$pids" ] || { kill $pids; wait $pids; } 2>/dev/null; rm -rf "$work"; }
trap cleanup EXIT
trap 'exit 130' INT TERM

# newman <environment> <folder>...: prints the run, and fails if it shows the key
newman() {
  local environment="$1" rc folders=()
  shift
  while [ $# -gt 0 ]; do folders+=(--folder "$1"); shift; done
  npx --yes "newman@$NEWMAN_VERSION" run "$COLLECTION" --environment "$environment" "${folders[@]}" \
    --timeout-request 60000 --reporters cli > "$work/newman.log" 2>&1
  rc=$?
  printf '%s' "$HEYGEN_API_KEY" > "$work/key"
  if grep -qFf "$work/key" "$work"/*.log; then stop "the API key is in the output, so it is not shown."; fi
  cat "$work/newman.log"
  grep -q 'assertions' "$work/newman.log" || stop "Newman did not run (exit $rc)."
  [ "$rc" = 0 ]
}

if [ "$mode" = live ]; then
  if [ -z "${HEYGEN_API_KEY:-}" ] && [ -f .env ]; then
    HEYGEN_API_KEY="$(sed -nE 's/^[[:space:]]*(export[[:space:]]+)?HEYGEN_API_KEY[[:space:]]*=[[:space:]]*//p' .env | tail -1)"
    HEYGEN_API_KEY="${HEYGEN_API_KEY#[\"\']}" HEYGEN_API_KEY="${HEYGEN_API_KEY%[\"\']}"
  fi
  if [ -z "${HEYGEN_API_KEY:-}" ] && [ -t 0 ]; then
    read -rsp "HeyGen API key (hidden): " HEYGEN_API_KEY; echo
  fi
  [ -n "${HEYGEN_API_KEY:-}" ] || stop "HEYGEN_API_KEY is not set."
  export HEYGEN_API_KEY

  # jq reads the key from its environment, so no command line shows it
  SPEND_CREDITS="$spend" jq '
    {heygenApiKey: env.HEYGEN_API_KEY, spendCredits: env.SPEND_CREDITS, heygenBaseUrl: env.HEYGEN_BASE_URL} as $v
    | .values |= map(.value = ($v[.key] // .value))' \
    postman/environments/live.postman_environment.json > "$work/environment.json" || stop "could not read the environment."
  if [ "$spend" = true ]; then
    newman "$work/environment.json" "$FREE" "$SPEND" || exit 1
  else
    newman "$work/environment.json" "$FREE"; rc=$?
    # The proof in the log: not one POST left this run
    if grep -qE '^[[:space:]]*(POST|PUT|PATCH|DELETE) ' "$work/newman.log"; then
      echo "postman: a call that isn't a GET was made in a free run." >&2; exit 1
    fi
    [ "$rc" = 0 ] || exit 1
    echo "No create calls were made, so no credits were spent."
  fi
  exit 0
fi

for tool in java mvn python3 curl; do command -v "$tool" >/dev/null || stop "$tool is not installed."; done
port="${PORT:-8080}" mock_port="${MOCK_PORT:-8091}"
for p in "$port" "$mock_port"; do
  curl -s -o /dev/null -m 2 "http://localhost:$p" && stop "port $p is in use. Set PORT or MOCK_PORT."
done

echo "postman: building heygen-service."
# No key here: with one set, the Maven tests would call the real HeyGen
env -u HEYGEN_API_KEY mvn -q -B compile dependency:build-classpath \
  -Dmdep.includeScope=runtime -Dmdep.outputFile=target/classpath.txt || stop "the build failed."

# A throwaway key. The mock refuses calls that don't carry it.
HEYGEN_API_KEY="offline-$(od -An -N12 -tx1 /dev/urandom | tr -d ' \n')"
export HEYGEN_API_KEY
python3 postman/mock-heygen.py "$mock_port" > "$work/mock.log" 2>&1 &
pids="$!"
HEYGEN_BASE_URL="http://localhost:$mock_port" java -cp "target/classes:$(cat target/classpath.txt)" \
  io.github.montanizstills.MainApplication --server.port="$port" > "$work/service.log" 2>&1 &
service=$!
pids="$pids $service"
tries=0
until curl -s -o /dev/null -m 2 "http://localhost:$port" && curl -s -o /dev/null -m 2 "http://localhost:$mock_port/__mock/calls"; do
  tries=$((tries + 1))
  if [ "$tries" -gt 90 ] || ! kill -0 "$service" 2>/dev/null; then
    tail -40 "$work/service.log" "$work/mock.log" >&2; stop "the service or the mock did not start."
  fi
  sleep 1
done

jq --arg s "http://localhost:$port" --arg m "http://localhost:$mock_port" \
  '{serviceUrl: $s, mockUrl: $m} as $v | .values |= map(.value = $v[.key])' \
  postman/environments/offline.postman_environment.json > "$work/environment.json" || stop "could not read the environment."
newman "$work/environment.json" "$OFFLINE"; rc=$?
echo "What the mock HeyGen was sent:"
sed 's/^/  /' "$work/mock.log"
[ "$rc" = 0 ] || { echo "The service's log, last lines:"; tail -30 "$work/service.log"; exit 1; }
