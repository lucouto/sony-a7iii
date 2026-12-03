#!/bin/bash
# Double-click in Finder to run a7tweaks in Terminal.
cd "$(dirname "$0")" || exit 1
if [ ! -x .venv/bin/python ]; then
  echo "First run: setting up Python environment..."
  /opt/homebrew/bin/python3.12 -m venv .venv && .venv/bin/pip install -q -r requirements.txt || { echo "Setup failed"; read -r; exit 1; }
fi
.venv/bin/python a7tweaks.py "$@"
echo; read -r -p "Press Return to close."
