#!/bin/zsh
set -eu
cd "${0:A:h}"
if ! /usr/bin/xcode-select -p >/dev/null 2>&1; then
  echo "需要 Apple Command Line Tools 提供的 Python 3。 / Install Apple Command Line Tools first."
  exit 1
fi
exec /usr/bin/python3 -I install.py
