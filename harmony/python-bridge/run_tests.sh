#!/usr/bin/env bash
# Run the python-bridge test-suite with the HarmonyOS host Python 3.12 runtime.
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
WORKSPACE="$(cd "$HERE/../.." && pwd)"
PYTHON="${M7A_PYTHON:-/storage/Users/currentUser/.harmonybrew/opt/python@3.12/bin/python3.12}"
SITE="$WORKSPACE/poc/runtime/py312/site"

if [[ ! -x "$PYTHON" ]]; then
  echo "Python 3.12 not found: $PYTHON (set M7A_PYTHON)" >&2
  exit 1
fi

cd "$HERE"
export PYTHONPATH="$SITE:$HERE${PYTHONPATH:+:$PYTHONPATH}"
if [[ $# -ge 1 ]]; then
  # Optional pattern filter, e.g. ./run_tests.sh 'test_host_adapter.py'
  PATTERN="$1"; shift
  exec "$PYTHON" -m unittest discover -s tests -p "$PATTERN" -v "$@"
fi
exec "$PYTHON" -m unittest discover -s tests -p 'test_*.py' -v
