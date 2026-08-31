#!/usr/bin/env bash
# Runs the BLACKOUT smoke test: loads the whole shared config layer under a
# Roblox stub and asserts the pure logic (inventory, economy, progression,
# migrations) behaves.
#
# Usage:  ./tools/smoketest.sh
#
# Requires python3 and the Luau CLI. `./tools/check.sh` fetches the CLI.

set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

if [[ ! -x "$ROOT/.tools/luau" ]]; then
	echo "==> fetching the Luau CLI"
	"$ROOT/tools/check.sh" >/dev/null
fi

exec python3 "$ROOT/tools/smoketest.py"
