#!/bin/bash
# Run the full pre-publish check suite. scripts/ci runs this same script on
# macOS and Linux, so the list lives in one place. The python-pptx interop checks are skipped when
# python-pptx is missing; with CI set, a missing python-pptx is a failure.
set -euo pipefail
cd "$(dirname "$0")/.."

run() {
    echo "==> $*"
    "$@"
}

run swift test
run swift build -c release
run python3 scripts/verify-advanced-reading.py
run python3 scripts/verify-math-3d-reading.py
run python3 scripts/verify-odp-semantic-reading.py
run python3 scripts/verify-remaining-reading.py
run python3 scripts/check-contract.py
run python3 scripts/check-public-api.py
if [[ "$(uname)" == Darwin ]]; then
    run python3 scripts/check-authoring-api.py
fi
run python3 scripts/build-feature-catalog.py --check
run python3 scripts/build-capabilities.py --check
run python3 scripts/check-public-content.py --history

if python3 -c 'import pptx' 2>/dev/null; then
    run python3 scripts/verify-interop.py
    run python3 scripts/verify-clone-interop.py
    run python3 scripts/verify-authoring-interop.py
elif [[ -n "${CI:-}" ]]; then
    echo 'python-pptx is required in CI (pip install python-pptx==1.0.2)' >&2
    exit 1
else
    echo '==> SKIPPED verify-interop.py, verify-clone-interop.py and verify-authoring-interop.py: python-pptx is not installed (pip install python-pptx==1.0.2)'
fi
run python3 scripts/verify-odp.py
run python3 scripts/probe-keynote.py --self-test

echo 'All checks passed.'
