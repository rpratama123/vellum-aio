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

mkdir "$work/tls"
openssl req -x509 -newkey rsa:2048 -nodes -days 1 -subj '/CN=api.deepseek.com' \
    -addext 'subjectAltName=DNS:api.deepseek.com' \
    -keyout "$work/tls/key.pem" -out "$work/tls/cert.pem" 2>"$work/openssl.log"
chmod 644 "$work/tls/cert.pem"

for provider in deepseek zai; do
    container="vellum-aio-hatch-$provider-${work##*.}"
    mkdir "$work/$provider"
    options=(--network none)
    if [[ $provider == deepseek ]]; then
        options+=(--add-host api.deepseek.com:127.0.0.1
            -v "$work/tls:/fixtures/tls:ro,Z"
            -e NODE_EXTRA_CA_CERTS=/fixtures/tls/cert.pem)
    fi
    "$engine" run -d --name "$container" --stop-timeout 45 \
        -v "$work/$provider:/data:Z" "${options[@]}" "$image" >/dev/null
    if [[ $provider == deepseek ]]; then
        "$engine" cp tests/mock-deepseek.py "$container:/tmp/mock-deepseek.py"
        "$engine" exec -d -u 0 -e VELLUM_AIO_TEST_KEY "$container" \
            python3 /tmp/mock-deepseek.py /fixtures/tls/cert.pem /fixtures/tls/key.pem
        code=
        for ((attempt=0; attempt<20; attempt++)); do
            code=$("$engine" exec "$container" curl --noproxy '*' -sS --max-time 2 \
                --cacert /fixtures/tls/cert.pem -o /dev/null -w '%{http_code}' \
                https://api.deepseek.com/models 2>/dev/null || true)
            if [[ $code == 401 ]]; then break; fi
            sleep 1
        done
        if [[ $code != 401 ]]; then
            echo 'The offline DeepSeek HTTPS fixture did not start' >&2
            exit 1
        fi
        model=deepseek-fixture-pro
        source=live
        limit=393216
    else
        model=glm-5.3
        source=preset
        limit=131072
    fi
    wait_for SETUP_REQUIRED
    python3 tests/interactive-setup.py "$container" "$provider"
    wait_for READY
    "$engine" exec "$container" vellum-aio doctor
    workspace=/data/home/instance/.vellum/workspace
    "$engine" exec "$container" jq -e --arg model "$model" --arg connection "aio-$provider" \
        '.llm.activeProfile == "initial-model" and (.llm.profiles["initial-model"] | .model == $model and (.provider_connection == $connection or .provider == $connection))' \
        "$workspace/config.json" >/dev/null
    "$engine" exec "$container" sqlite3 "$workspace/data/db/assistant.db" \
        "SELECT json_object('models',json(models),'diagnostics',json(diagnostics)) FROM provider_connections WHERE name='aio-$provider';" |
        jq -e --arg model "$model" --arg source "$source" --argjson limit "$limit" \
            '.diagnostics.catalog.source == $source and any(.models[]; .id == $model and .maxOutputTokens == $limit)' >/dev/null
    "$engine" logs "$container" >"$work/$container.log" 2>&1
    if grep -Fq "$VELLUM_AIO_TEST_KEY" "$work/$container.log"; then
        echo 'A test key appeared in the container log' >&2
        exit 1
    fi
    "$engine" rm -f "$container" >/dev/null
    container=
    echo "Hatched $provider with its saved catalog and selected profile"
done
