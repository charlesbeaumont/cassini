#!/bin/sh
# Prints the CHANGELOG.md section for a version (from "## [x.y.z]" up to the next "## [" heading or the link list),
# used as the GitHub release notes. Usage: Scripts/release-notes.sh 0.1.0
set -eu
version="${1:?usage: release-notes.sh <version>}"
awk -v v="$version" '
  index($0, "## [" v "]") == 1 { found = 1; next }
  found && /^## \[/ { exit }
  found && /^\[[^]]+\]: / { exit }
  found { print }
' CHANGELOG.md | sed -e '/./,$!d'
