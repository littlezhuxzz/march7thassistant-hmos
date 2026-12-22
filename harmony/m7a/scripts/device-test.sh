#!/bin/sh
# Install the current HAP, run one stage, and print the result files.
# Usage: scripts/device-test.sh [stage_script] [wait_seconds]
#   HDC_TARGET overrides the device serial (default 127.0.0.1:45037).
set -eu
HERE=$(cd "$(dirname "$0")/.." && pwd)
DEVICE=${HDC_TARGET:-127.0.0.1:45037}
STAGE=${1:-stage_proof.py}
WAIT=${2:-20}
BUNDLE=com.littlezhuxzz.march7thassistant
FILES=/data/app/el2/100/base/$BUNDLE/haps/entry/files
HAP=$HERE/entry/build/default/outputs/default/entry-default-signed.hap

hdc -t "$DEVICE" install -r "$HAP" | tail -2
hdc -t "$DEVICE" shell aa force-stop $BUNDLE || true
hdc -t "$DEVICE" shell aa start -a EntryAbility -b $BUNDLE --ps m7a_stage "$STAGE"
sleep "$WAIT"
echo "=== status ==="
hdc -t "$DEVICE" shell "cat $FILES/py-status.json; echo"
echo "=== console (tail) ==="
hdc -t "$DEVICE" shell "tail -30 $FILES/py-console.log"
case "$STAGE" in
  stage_proof.py)   OUT=py-proof.txt ;;
  stage_imports.py) OUT=py-imports.txt ;;
  stage_ocr.py)     OUT=py-ocr.txt ;;
  stage_info.py)    OUT=py-info.txt ;;
  stage_ext.py)     OUT=py-ext.txt ;;
  *) OUT="" ;;
esac
if [ -n "$OUT" ]; then
  echo "=== $OUT ==="
  hdc -t "$DEVICE" shell "cat $FILES/$OUT 2>/dev/null" || true
fi
