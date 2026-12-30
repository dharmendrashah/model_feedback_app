#!/usr/bin/env bash
# Decide the next release version from the git history. No file is edited.
#
# Base      : the newest tag named vX.Y.Z. Before the first tag, the version in pubspec.yaml.
# Bump      : commits since that tag decide it (Conventional Commits).
#               "type!:" in a subject or "BREAKING CHANGE" in a body -> major
#               "feat:"                                              -> minor
#               anything else                                        -> patch
# First tag : the pubspec version ships as it is, with no bump.
# Build no. : the number of commits on HEAD, so it only goes up.
#
# Prints key=value lines (version, build, tag, skip) and also appends them to $GITHUB_OUTPUT when set.
set -euo pipefail
cd "$(dirname "$0")/../.."

emit() { echo "$1"; [ -z "${GITHUB_OUTPUT:-}" ] || echo "$1" >> "$GITHUB_OUTPUT"; }

build=$(git rev-list --count HEAD)
last=$(git describe --tags --match 'v[0-9]*.[0-9]*.[0-9]*' --abbrev=0 2>/dev/null || true)

if [ -n "$last" ] && [ "$(git rev-list -n1 "$last")" = "$(git rev-parse HEAD)" ]; then
  emit "version=${last#v}"; emit "build=$build"; emit "tag=$last"; emit "skip=true"
  exit 0
fi

if [ -z "$last" ]; then
  next=$(sed -n 's/^version: *\([0-9]*\.[0-9]*\.[0-9]*\).*/\1/p' pubspec.yaml | head -1)
  [ -n "$next" ] || { echo "No version in pubspec.yaml" >&2; exit 1; }
else
  IFS=. read -r major minor patch <<< "${last#v}"
  log=$(git log --format='%s%n%b%n==END==' "$last"..HEAD)
  if echo "$log" | grep -qE '^[a-z]+(\([^)]*\))?!:|^BREAKING[ -]CHANGE'; then
    next="$((major + 1)).0.0"
  elif echo "$log" | grep -qE '^feat(\([^)]*\))?:'; then
    next="$major.$((minor + 1)).0"
  else
    next="$major.$minor.$((patch + 1))"
  fi
fi

emit "version=$next"; emit "build=$build"; emit "tag=v$next"; emit "skip=false"
