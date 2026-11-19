#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
node design/icons/scripts/export-native.mjs
node design/icons/scripts/check-native.mjs "$@"
