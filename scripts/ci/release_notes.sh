#!/usr/bin/env bash
# Prints a release's description (Markdown), for the build workflow.
# Settings (environment): BRANCH, COMMIT, RUN_NUMBER, and VERSION for a version
# release (empty for the dev-build release).
set -euo pipefail
: "${BRANCH:?}" "${COMMIT:?}" "${RUN_NUMBER:?}"
VERSION=${VERSION:-}

if [ -n "$VERSION" ]; then
	echo "Hoop Jones remake $VERSION (commit ${COMMIT::7}, build $RUN_NUMBER)."
else
	echo "Latest automatic build of \`$BRANCH\` (commit ${COMMIT::7}, build $RUN_NUMBER, $(date -u '+%Y-%m-%d %H:%M UTC')), replaced by every new build."
fi

cat <<NOTES

**None of the original game's files are included.** Put your own copy of Hoop Jones (the iPhone app's .ipa) in the \`data\` folder next to the game, then start it. See data/README.txt in each download, and the README for the command-line options (\`--portable\` and others).

| Download | For |
|---|---|
| hoopjones-x86_64-windows.zip | Windows, 64-bit |
| hoopjones-arm64-windows.zip | Windows on ARM |
| hoopjones-i686-windows.zip | Windows, 32-bit |
| hoopjones-x86_64-linux.tar.gz | Linux, 64-bit PC |
| hoopjones-arm64-linux.tar.gz | Linux on ARM64, e.g. Raspberry Pi 4 or 5 with the 64-bit OS |
| hoopjones-arm32-linux.tar.gz | Linux on 32-bit ARM, e.g. Raspberry Pi 4 or 5 with the 32-bit OS |
| hoopjones-i686-linux.tar.gz | Linux, 32-bit PC |
| hoopjones-web.zip | Put on a web server; the game asks for the .ipa in the browser |
| SHA256SUMS.txt | Checksums of the downloads |

An unofficial fan remake, not affiliated with or endorsed by Merit, Megatouch or AMI Entertainment.
NOTES
