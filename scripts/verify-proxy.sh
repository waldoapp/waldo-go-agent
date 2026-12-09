#!/usr/bin/env bash
#
# Downloads all modules into an empty, throwaway module cache with request
# logging enabled, and fails unless every host contacted is the Cloudsmith
# proxy named by GOPROXY. Credentials come from ~/.netrc.

set -euo pipefail

proxy="$(go env GOPROXY)"

case "$proxy" in
    ""|direct|off|*,*|*"|"*)
        echo "error: GOPROXY must be a single Cloudsmith URL (got: '$proxy')" >&2
        exit 1
        ;;
esac

allowed="${proxy#https://}"
allowed="${allowed%%/*}"

tmp="$(mktemp -d)"

trap 'chmod -R u+w "$tmp"; rm -rf "$tmp"' EXIT

if ! GOMODCACHE="$tmp/mod" go mod download -x >"$tmp/log" 2>&1; then
    if grep -q 'assignment to entry in nil map' "$tmp/log"; then
        # Go 1.24.0 panics in cmd/go/internal/auth when -x is combined with
        # a credential from ~/.netrc. The credential was found; the Go
        # toolchain, not the proxy, is at fault.
        echo "error: your Go toolchain ($(go version)) crashed while logging credentials (-x)." >&2
        echo "       Upgrade to the latest Go release and re-run." >&2
    else
        cat "$tmp/log" >&2
    fi
    echo "error: module download failed" >&2
    exit 1
fi

hosts="$(grep -Eo 'https?://[^/[:space:]]+' "$tmp/log" | sed -E 's|https?://||' | sort -u || true)"

if [ -z "$hosts" ]; then
    echo "error: no network requests observed; cannot verify" >&2
    exit 1
fi

echo "Hosts contacted:"
echo "$hosts" | sed 's/^/  /'

others="$(echo "$hosts" | grep -vxF "$allowed" || true)"

if [ -n "$others" ]; then
    echo "error: contacted hosts other than $allowed" >&2
    exit 1
fi

echo "OK: only $allowed was consulted"
