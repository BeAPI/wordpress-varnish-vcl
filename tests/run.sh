#!/bin/sh
# Runs the test suites:
#   vtc      varnishtest, each VCL rule against mock backends (tests/vtc)
#   compose  integration stack, fake WordPress origin and real imgproxy (tests/compose)
# Usage: tests/run.sh [all|vtc|compose] [file.vtc ...]
#        VARNISH_IMAGE=varnish:6.0 tests/run.sh   to change the Varnish version
set -eu

cd "$(dirname "$0")/.."
export VARNISH_IMAGE=${VARNISH_IMAGE:-varnish:7.6}

suite=${1:-all}
[ $# -gt 0 ] && shift
case $suite in
    all|vtc|compose) ;;
    *) echo "usage: tests/run.sh [all|vtc|compose] [file.vtc ...]" >&2; exit 2 ;;
esac

status=0

if [ "$suite" != compose ]; then
    [ $# -eq 0 ] && set -- tests/vtc/*.vtc
    docker run --rm -v "$PWD:/repo:ro" -w /repo --entrypoint varnishtest "$VARNISH_IMAGE" -k -j 4 "$@" || status=1
fi

if [ "$suite" != vtc ]; then
    # Throwaway imgproxy key/salt, generated per run: nothing to keep in the repository.
    IMGPROXY_KEY=$(openssl rand -hex 32)
    IMGPROXY_SALT=$(openssl rand -hex 32)
    export IMGPROXY_KEY IMGPROXY_SALT

    compose="docker compose -f tests/compose/compose.yml"
    trap '$compose down --volumes --remove-orphans >/dev/null 2>&1' EXIT
    $compose up --quiet-pull --abort-on-container-exit --exit-code-from tests --attach tests || status=1
fi

exit $status
