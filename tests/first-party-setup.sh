#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
export CONTAINER_ENGINE=${CONTAINER_ENGINE:-docker}
engine=$CONTAINER_ENGINE
image=${1:-vellum-aio:0.12.7}
mkdir -p .build
work=$(mktemp -d "$PWD/.build/first-party-setup.XXXXXXXX")
container=
export VELLUM_AIO_TEST_KEY="fixture-$(python3 -c 'import uuid; print(uuid.uuid4().hex)')"

cleanup() {
    if [[ -n $container ]]; then
        "$engine" logs "$container" >"$work/$container.log" 2>&1 || true
        "$engine" rm -f "$container" >/dev/null 2>&1 || true
    fi
    echo "Test evidence in $work"
}
trap cleanup EXIT

wait_for() {
    for ((attempt=0; attempt<150; attempt++)); do
        if [[ $("$engine" exec "$container" vellum-aio status 2>/dev/null || true) == "$1" ]]; then
            return
        fi
        sleep 1
    done
    "$engine" exec "$container" vellum-aio status
    return 1
}

request() {
    local route=$1
    shift
    "$engine" exec "$container" curl --noproxy '*' -fsS --max-time 15 \
        -H "Authorization: Bearer $access" "$@" "http://127.0.0.1:7840$route"
}

check_usage() {
    local pairing device pair_body from to send conversation
    pairing=$("$engine" exec "$container" vellum-aio pair --url https://assistant.example.com --app --json)
    device=$(python3 -c 'import uuid; print(uuid.uuid4())')
    pair_body=$(jq -nc --arg code "$(jq -er .deviceCode <<<"$pairing")" --arg device "$device" \
        '{deviceCode:$code, deviceId:$device, platform:"cli"}')
    access=
    access=$(request /v1/remote-web/pairing-token -H 'Content-Type: application/json' \
        --data-binary "$pair_body" | jq -er .accessToken)
    if [[ $provider == anthropic ]]; then
        request '/v1/inference/models?provider=anthropic' | jq -e \
            'any(.models[]; .id == "claude-fable-5-2" and .maxOutputTokens == 128000) and
             any(.models[]; .id == "claude-haiku-5-5" and .maxOutputTokens == 128000)' >/dev/null
    fi
    from=$(python3 -c 'import time; print(int(time.time() * 1000) - 60000)')
    send=$(request /v1/messages -H 'Content-Type: application/json' --data-binary \
        '{"content":"Check estimated usage","sourceChannel":"vellum","interface":"vellum","inferenceProfile":"initial-model"}')
    conversation=$(jq -er .conversationId <<<"$send")
    to=$(python3 -c 'import time; print(int(time.time() * 1000) + 120000)')
    for ((attempt=0; attempt<45; attempt++)); do
        if check_inspector "$conversation" >/dev/null; then
            break
        fi
        sleep 1
    done
    check_inspector "$conversation"
    request "/v1/usage/totals?from=$from&to=$to" | jq -e --argjson amount "$cost" \
        '.pricedEventCount > 0 and .totalEstimatedCostUsd >= $amount - 0.0000000001'
    echo "Verified estimated $provider cost in Usage and the conversation inspector"
}

check_inspector() {
    request "/v1/conversations/llm-context?conversationId=$1&view=summary" |
        jq -e --arg provider "$provider" --arg model "$model" --argjson amount "$cost" \
            '.conversationTotalEstimatedCostUsd >= $amount - 0.0000000001 and
             any(.logs[].summary;
                .provider == $provider and .model == $model and .cacheReadInputTokens == 800 and
                .estimatedCostUsd > $amount - 0.0000000001 and .estimatedCostUsd < $amount + 0.0000000001)'
}

mkdir "$work/tls"
openssl req -x509 -newkey rsa:2048 -nodes -days 1 -subj '/CN=api.deepseek.com' \
    -addext 'subjectAltName=DNS:api.deepseek.com,DNS:api.z.ai,DNS:api.anthropic.com' \
    -keyout "$work/tls/key.pem" -out "$work/tls/cert.pem" 2>"$work/openssl.log"
chmod 644 "$work/tls/cert.pem"

for provider in deepseek zai anthropic; do
    container="vellum-aio-hatch-$provider-${work##*.}"
    mkdir "$work/$provider"
    "$engine" run -d --name "$container" --stop-timeout 45 --network none \
        --add-host api.deepseek.com:127.0.0.1 --add-host api.z.ai:127.0.0.1 \
        --add-host api.anthropic.com:127.0.0.1 \
        -v "$work/tls:/fixtures/tls:ro,Z" -e NODE_EXTRA_CA_CERTS=/fixtures/tls/cert.pem \
        -v "$work/$provider:/data:Z" "$image" >/dev/null
    "$engine" cp tests/mock-first-party.py "$container:/tmp/mock-first-party.py"
    "$engine" exec -d -u 0 -e VELLUM_AIO_TEST_KEY "$container" \
        python3 /tmp/mock-first-party.py /fixtures/tls/cert.pem /fixtures/tls/key.pem
    code=
    for ((attempt=0; attempt<20; attempt++)); do
        code=$("$engine" exec "$container" curl --noproxy '*' -sS --max-time 2 \
            --cacert /fixtures/tls/cert.pem -o /dev/null -w '%{http_code}' \
            https://api.deepseek.com/models 2>/dev/null || true)
        if [[ $code == 401 ]]; then break; fi
        sleep 1
    done
    if [[ $code != 401 ]]; then
        echo 'The offline HTTPS fixture did not start' >&2
        exit 1
    fi
    connection="aio-$provider"
    case "$provider" in
        deepseek)
            model=deepseek-v4-pro
            source=live
            limit=393216
            cost=0.0003476
            ;;
        zai)
            model=glm-5.3
            source=preset
            limit=131072
            cost=0.000928
            ;;
        anthropic)
            model=claude-haiku-5-5
            connection=anthropic-personal
            cost=0.000078
            ;;
    esac
    wait_for SETUP_REQUIRED
    python3 tests/interactive-setup.py "$container" "$provider"
    wait_for READY
    "$engine" exec "$container" vellum-aio doctor
    workspace=/data/home/instance/.vellum/workspace
    "$engine" exec "$container" jq -e --arg model "$model" --arg connection "$connection" \
        '.llm.activeProfile == "initial-model" and (.llm.profiles["initial-model"] | .model == $model and (.provider_connection == $connection or .provider == $connection))' \
        "$workspace/config.json" >/dev/null
    if [[ $provider != anthropic ]]; then
        "$engine" exec "$container" sqlite3 "$workspace/data/db/assistant.db" \
            "SELECT json_object('models',json(models),'diagnostics',json(diagnostics)) FROM provider_connections WHERE name='$connection';" |
            jq -e --arg model "$model" --arg source "$source" --argjson limit "$limit" \
                '.diagnostics.catalog.source == $source and any(.models[]; .id == $model and .maxOutputTokens == $limit)' >/dev/null
    fi
    check_usage
    "$engine" logs "$container" >"$work/$container.log" 2>&1
    if grep -Fq "$VELLUM_AIO_TEST_KEY" "$work/$container.log"; then
        echo 'A test key appeared in the container log' >&2
        exit 1
    fi
    "$engine" rm -f "$container" >/dev/null
    container=
    echo "Hatched $provider with the selected profile"
done
