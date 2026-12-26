#!/bin/bash
# Linux: the same check list as macOS.
# image: swift:6.4-noble
set -euo pipefail
apt-get -qq update
apt-get -qq install -y --no-install-recommends python3-pip zlib1g-dev >/dev/null
python3 -m pip install --quiet --break-system-packages python-pptx==1.0.2
swift --version
scripts/check-all.sh
