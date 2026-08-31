#!/usr/bin/env bash
# Syntax-checks every Luau source file in the project.
#
# Usage:  ./tools/check.sh
#
# Downloads the official Luau CLI into .tools/ on first run, then compiles
# every .luau file. Compilation catches syntax errors without needing Studio.
# For deeper type checking run `luau-analyze --settings .luaurc src` or use
# luau-lsp / Rojo's sourcemap in your editor.

set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TOOLDIR="$ROOT/.tools"
LUAU_COMPILE="${LUAU_COMPILE:-$TOOLDIR/luau-compile}"

if [[ ! -x "$LUAU_COMPILE" ]]; then
	echo "==> luau-compile not found, downloading Luau CLI into .tools/"
	mkdir -p "$TOOLDIR"
	case "$(uname -s)" in
		Darwin) ASSET="luau-macos.zip" ;;
		Linux)  ASSET="luau-ubuntu.zip" ;;
		*)      echo "Unsupported platform. Set LUAU_COMPILE to a luau-compile binary."; exit 1 ;;
	esac
	curl -sSL -o "$TOOLDIR/luau.zip" \
		"https://github.com/luau-lang/luau/releases/latest/download/$ASSET" || exit 1
	unzip -o -q "$TOOLDIR/luau.zip" -d "$TOOLDIR" || exit 1
	chmod +x "$TOOLDIR/luau-compile"
	LUAU_COMPILE="$TOOLDIR/luau-compile"
fi

fail=0
count=0
while IFS= read -r -d '' file; do
	count=$((count + 1))
	if ! out="$("$LUAU_COMPILE" --binary "$file" 2>&1 >/dev/null)"; then
		fail=$((fail + 1))
		echo "FAIL ${file#"$ROOT"/}"
		echo "$out" | sed 's/^/     /'
	fi
done < <(find "$ROOT/src" -name "*.luau" -print0 | sort -z)

echo "----------------------------------------"
if [[ $fail -eq 0 ]]; then
	echo "OK: $count file(s) compiled cleanly."
else
	echo "$fail of $count file(s) failed to compile."
	exit 1
fi
