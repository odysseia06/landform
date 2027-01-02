#!/usr/bin/env bash
# Build the Godot extension in debug and release and copy both libraries into addon/landform/bin/,
# where landform.gdextension expects them. Usage: tools/build.sh
set -euo pipefail
cd "$(dirname "$0")/.."
: "${GDRUST_GODOT_BIN:?Set GDRUST_GODOT_BIN to your Godot 4.8 executable. On Windows, give its Windows path}"
host=$(rustc -vV | sed -n 's/^host: //p')
case "$host" in
x86_64-pc-windows-*) built=landform_godot.dll name=landform_godot.windows system=x86_64.dll ;;
aarch64-apple-darwin) built=liblandform_godot.dylib name=liblandform_godot.macos system=arm64.dylib ;;
*)
	echo "landform.gdextension has no library for $host." >&2
	exit 1
	;;
esac
target_dir=${CARGO_TARGET_DIR:-target}
bin=addon/landform/bin
mkdir -p "$bin"
cargo build --locked -p landform_godot
cargo build --locked -p landform_godot --release

# The Godot editor loads a copy of the library, but a running game or test run locks the library itself on
# Windows, so this can fail. macOS remembers the signature of a library it has loaded and kills a program that
# finds other code in the same file, so the old file goes first.
copy_library() {
	if ! { rm -f "$2" && cp "$1" "$2"; }; then
		echo "Could not copy $1 to $2: stop any running game or test run that has the extension loaded, then build again." >&2
		exit 1
	fi
	echo "Built $2"
}
for kind in debug release; do
	copy_library "$target_dir/$kind/$built" "$bin/$name.$kind.$system"
done
