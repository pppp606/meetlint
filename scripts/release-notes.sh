#!/bin/sh
# Prints the notes of one version from CHANGELOG.md, with how to install, for the release on GitHub:
#   gh release create v0.1.2 dist/Meetlint.dmg --title "Meetlint 0.1.2" --notes-file <(scripts/release-notes.sh 0.1.2)
set -e
cd "$(dirname "$0")/.."
version=${1#v}
[ -n "$version" ] || { echo "Usage: release-notes.sh <version>" >&2; exit 2; }
notes=$(awk -v v="$version" '
    /^## / { if (found) exit; if ($2 == v) { found = 1; next } }
    found { print }
' CHANGELOG.md)
[ -n "$notes" ] || { echo "Error: CHANGELOG.md has no section for $version (## $version — <date>)" >&2; exit 1; }
printf '%s\n' "$notes" | sed -e 's/^### /## /'
cat <<'INSTALL'

## Install or update

Download **Meetlint.dmg** below, open it, and drag Meetlint into Applications (replacing the old one). Or, with Homebrew:
`brew install --cask pppp606/tap/meetlint`, or `brew upgrade --cask meetlint` to update.

It needs macOS 26 or later on Apple silicon, and [Claude Code](https://claude.com/claude-code) installed and signed in.
INSTALL
