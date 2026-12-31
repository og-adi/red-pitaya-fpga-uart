#!/usr/bin/env bash
set -euo pipefail

HOST="${1:-rp-f0a15a.local}"
USER="${2:-root}"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(cd "${SCRIPT_DIR}/.." && pwd)"
BIT_FILE="${ROOT_DIR}/build/red_pitaya_uart_top.bit"

echo "Probing ${USER}@${HOST}..."
ssh "${USER}@${HOST}" "echo MODEL=\$(/opt/redpitaya/bin/monitor -f 2>/dev/null || echo unknown); cat /opt/redpitaya/fpga/version.txt 2>/dev/null || true; uname -r"

if [[ -f "${BIT_FILE}" ]]; then
  echo "Uploading ${BIT_FILE} -> ${USER}@${HOST}:/root/..."
  scp "${BIT_FILE}" "${USER}@${HOST}:/root/red_pitaya_uart_top.bit"
else
  echo "Note: ${BIT_FILE} not found yet. Run Vivado build first:"
  echo "  vivado -mode batch -source scripts/build_vivado.tcl"
fi

python3 "${ROOT_DIR}/scripts/rp_uart_hardware_check.py" --host "${HOST}" --user "${USER}"
