#!/bin/sh
# Publish a single tested snapshot. Run only when a release has been requested.
set -eu
cd "$(git rev-parse --show-toplevel)"
if [ -n "$(git status --porcelain)" ]; then
  echo "Commit the intended batch on a local branch before publishing." >&2
  exit 1
fi
release=$(git rev-parse --verify HEAD)
git fetch origin main
base=$(git rev-parse FETCH_HEAD)
if [ "$release" = "$base" ]; then
  echo "Already published."
  exit 0
fi
git merge-base --is-ancestor "$base" "$release" || {
  echo "Main has changed. Reconcile the changes and test again." >&2
  exit 1
}
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
git archive --format=tar -o "$tmp/release.tar" "$release"
mkdir "$tmp/site"
tar -xf "$tmp/release.tar" -C "$tmp/site"
python3 "$tmp/site/scripts/check-pilot.py"
git push origin "$release:refs/heads/main"
