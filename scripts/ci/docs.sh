#!/bin/bash
# The API reference, published to the gh-pages branch.
# site: .build/documentation
set -euo pipefail
scripts/build-docs.sh .build/documentation
