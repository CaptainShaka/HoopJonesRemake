#!/usr/bin/env bash
# Exports the game for every platform and packages each build for download, named by CPU and
# system (hoopjones-x86_64-windows.zip, ...). The build workflow runs this; it also works on any
# Linux machine with Godot and the export templates installed.
#
# Usage: scripts/build_release.sh [project dir] [output dir]      (defaults: HoopJones build)
#   Exports go to <output dir>/export/<platform>/, the downloads to <output dir>/release/,
#   with SHA256SUMS.txt listing each download's checksum.
#
# Needs: godot (or $GODOT), zip, tar and sha256sum.
#
# No build contains any of the original game's files. Each desktop download comes with an empty
# data folder and a note saying to put the player's own .ipa in it.
set -euo pipefail

PROJECT=$(realpath "${1:-HoopJones}")
OUT=$(realpath -m "${2:-build}")
GODOT=${GODOT:-godot}
# Start of every download's name.
NAME=${PACKAGE_NAME:-hoopjones}

EXPORT="$OUT/export"
RELEASE="$OUT/release"
rm -rf "$EXPORT" "$RELEASE"
mkdir -p "$EXPORT" "$RELEASE"

# Preset (as in export_presets.cfg) | download name after "$NAME-" | executable | kind
DESKTOP=(
	"Windows Desktop|x86_64-windows|HoopJones.exe|windows"
	"Windows Desktop (32-bit)|i686-windows|HoopJones.exe|windows"
	"Windows Desktop (ARM64)|arm64-windows|HoopJones.exe|windows"
	"Linux|x86_64-linux|HoopJones.x86_64|linux"
	"Linux (32-bit)|i686-linux|HoopJones.x86_32|linux"
	"Linux (ARM64)|arm64-linux|HoopJones.arm64|linux"
	"Linux (ARM32)|arm32-linux|HoopJones.arm32|linux"
)

# Exports one preset to a file with Godot, and fails if nothing was written.
export_preset() { # preset, output file
	echo "::group::Export $1"
	mkdir -p "$(dirname "$2")"
	(cd "$PROJECT" && "$GODOT" --headless --export-release "$1" "$2")
	test -s "$2" || { echo "::error::Export of '$1' made nothing at $2"; exit 1; }
	echo "::endgroup::"
}

# The note in each download's data folder.
data_readme() {
	cat <<'EOF'
Put your copy of Hoop Jones in this folder: the iPhone app's .ipa file (a .zip of HoopJones.app,
or the HoopJones.app folder, works too). Then start the game. It prepares the original art and
sounds once, which takes under a minute, and starts straight away after that.

This remake contains none of the original game's files, so it can't run without your copy.
EOF
}

# The licences that go with every download: the fonts built into the game keep their own
# (Twemoji's CC BY 4.0 asks for credit wherever it's shared), and the remake's code is public
# domain.
licenses() { # folder to put licenses/ in
	mkdir -p "$1/licenses"
	cp "$PROJECT"/assets/fonts/*LICENSE*.txt "$PROJECT"/assets/fonts/LPPL-*.txt "$1/licenses/"
	cp "$PROJECT/../LICENSE" "$1/licenses/HoopJones-LICENSE.txt"
	cat > "$1/licenses/README.txt" <<'EOF'
Hoop Jones (Godot remake): the code is public domain under the Unlicense (HoopJones-LICENSE.txt).

Fonts built into the game, each under its own licence:
- TeX Gyre Heros, by GUST e-foundry: GUST Font License (TeXGyreHeros-LICENSE.txt), based on the
  LaTeX Project Public License 1.3c (LPPL-1.3c.txt).
- DSEG7 Classic, by keshikan: SIL Open Font License 1.1 (DSEG-LICENSE.txt).
- Twemoji Mozilla, emoji art by Twitter, Inc and other contributors: CC BY 4.0
  (Twemoji-LICENSE.txt).
EOF
}

# --- Windows and Linux: the executable (game data embedded), data/README.txt and licenses/ ---
for row in "${DESKTOP[@]}"; do
	IFS='|' read -r preset key exe kind <<<"$row"
	dir="$EXPORT/$key"
	export_preset "$preset" "$dir/$exe"
	mkdir -p "$dir/data"
	data_readme > "$dir/data/README.txt"
	licenses "$dir"
	if [ "$kind" = windows ]; then
		# Notepad-friendly line endings
		sed -i 's/$/\r/' "$dir/data/README.txt" "$dir/licenses/README.txt"
		(cd "$dir" && zip -q -r -X "$RELEASE/$NAME-$key.zip" .)
	else
		chmod +x "$dir/$exe"
		# tar keeps the executable bit, which a zip extracted on Linux often loses.
		tar -czf "$RELEASE/$NAME-$key.tar.gz" -C "$dir" .
	fi
done

# --- Web: the files to put on a web server, and licenses/ ---
export_preset "Web" "$EXPORT/web/index.html"
licenses "$EXPORT/web"
(cd "$EXPORT/web" && zip -q -r -X "$RELEASE/$NAME-web.zip" .)

(cd "$RELEASE" && sha256sum -- * > SHA256SUMS.txt && cat SHA256SUMS.txt)
ls -la "$RELEASE"
