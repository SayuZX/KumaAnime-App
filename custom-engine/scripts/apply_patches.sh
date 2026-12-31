#!/usr/bin/env bash
source "$(dirname "$0")/common.sh"
revision "$ORIGIN" "$KUMA_SHA"
check_sdk
python3 "$HERE/port.py" "$SDK" "$ORIGIN" "$@"
