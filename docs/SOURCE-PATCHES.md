# Upstream changes

The build inserts the loopback hostname in the single `Bun.serve` listener in `gateway/src/index.ts` and fails if the insertion does not match exactly once. The local gateway remains available to the console and the bundled nginx process.

The AIO adapter calls upstream `buildIngressNginxConfig` and `buildRemoteWebIndexHtml` and changes the listen address from loopback to the container interface. It places nginx temporary directories under `/run/vellum` for the unprivileged process. The original route restrictions, edge headers, relative redirects, and streaming settings are carried through. The external ingress is TCP 7840.

## Firefox request bodies

The [web client patch](../patches/firefox-request-body.patch) makes the self-hosted request interceptor read the body with `Request.blob()` for methods that can carry one. Firefox can expose a null `Request.body` after the generated API client's request is copied, even when `blob()` still returns the original payload. The skipped read caused the daemon to receive empty chat, settings, and telemetry requests. The patch preserves Blob buffering for uploads and keeps GET and HEAD requests bodyless.

## First-party model discovery

The [first-party discovery patch](../patches/first-party-model-discovery.patch) imports DeepSeek's authenticated model catalog and provides a published model preset for the Z.ai Standard API. Optional token limits are stored with each connection's models. The profile editor and runtime use those limits for input and output budgets, and the Chat Completions adapter uses the providers' documented output-token field.

The [provider catalog status patch](../patches/provider-catalog-status.patch) records catalog source, refresh outcomes, and selected-model checks on each connection. It adds a nullable diagnostics column for existing installs and keeps refresh and inference testing separate in the provider editor.
