#!/bin/bash
# Packs the Linux app into linux/build/OwlBreak-linux.tar.gz (a folder named OwlBreak with the .py files).
set -euo pipefail
cd "$(dirname "$0")"
rm -rf build
mkdir -p build/OwlBreak
cp src/*.py build/OwlBreak/
chmod 755 build/OwlBreak/owlbreak.py
python3 -m py_compile build/OwlBreak/*.py
rm -rf build/OwlBreak/__pycache__
tar --sort=name --owner=0 --group=0 --numeric-owner -czf build/OwlBreak-linux.tar.gz -C build OwlBreak
ls -l build/OwlBreak-linux.tar.gz
