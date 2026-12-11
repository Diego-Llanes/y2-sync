#!/bin/bash
# Cuts a release: checks, builds, tests, tags, then (after you say yes) pushes, makes the GitHub release
# and updates the Homebrew formula in the tap.
#
#   scripts/release.sh [version] [--tap <path to homebrew-tap>] [--dry-run]
#
# With no version it uses the newest one in CHANGELOG.md. --dry-run checks everything and changes nothing.
set -euo pipefail
cd "$(dirname "$0")/.."

version="" tap="../homebrew-tap" dry=0
while [ $# -gt 0 ]; do
  case $1 in
    --dry-run) dry=1 ;;
    --tap) tap=${2:?--tap needs a path}; shift ;;
    -*) echo "Unknown option $1" >&2; exit 2 ;;
    *) version=$1 ;;
  esac
  shift
done

die() { echo "Error: $*" >&2; exit 1; }
step() { echo; echo "==> $*"; }
# Runs a command that changes something; in a dry run only says what it would do.
run() { if [ $dry = 1 ]; then echo "  [dry run] $*"; else "$@"; fi; }

[ -n "$version" ] || version=$(sed -n 's/^## \[\{0,1\}\([0-9][0-9.]*\).*/\1/p' CHANGELOG.md | head -1)
[[ $version =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || die "version '$version' is not like 1.2.3"
tag="v$version"
repo="Diego-Llanes/y2-sync"
formula="$tap/Formula/y2-sync.rb"

step "Checking"
[ "$(git branch --show-current)" = main ] || die "not on main"
[ -z "$(git status --porcelain)" ] || die "working tree is not clean"
grep -Eq "^## \[?$version\]?( |$)" CHANGELOG.md || die "CHANGELOG.md has no '## $version' heading"
git rev-parse -q --verify "refs/tags/$tag" >/dev/null && die "tag $tag already exists"
[ -f "$formula" ] || die "no formula at $formula (use --tap <path>)"
[ -z "$(git -C "$tap" status --porcelain)" ] || die "the tap has uncommitted changes"
[ "$(git -C "$tap" branch --show-current)" = main ] || die "the tap is not on main"
command -v gh >/dev/null || die "gh is not installed"
gh auth status >/dev/null 2>&1 || die "gh is not logged in"
echo "Releasing $tag from $(git rev-parse --short HEAD)"

# Release notes: the changelog text under this version's heading.
notes=$(mktemp)
awk -v v="$version" '/^## /{p = ($0 ~ "^## \\[?" v "\\]?( |$)"); next} p' CHANGELOG.md | sed '/./,$!d' > "$notes"
[ -s "$notes" ] || die "the changelog entry for $version is empty"

if [ $dry = 1 ]; then
  step "Build and tests"; echo "  [dry run] would run build-app.sh (into a temp folder) and tests/run.sh"
else
  step "Building"
  out=$(mktemp -d)
  Y2_OUT=$out ./build-app.sh
  rm -rf "$out"
  step "Testing (takes a few minutes)"
  tests/run.sh
fi

step "Setting the version and tagging"
if [ "$(<VERSION)" != "$version" ]; then
  if [ $dry = 1 ]; then echo "  [dry run] would set VERSION to $version and commit it"
  else echo "$version" > VERSION; git add VERSION; git commit -q -m "Release $version"; fi
fi
run git tag -a "$tag" -m "Y2 Sync $version"

cat <<EOF

About to publish:
  - push main and $tag to github.com/$repo
  - create the GitHub release $tag with these notes:
$(sed 's/^/      /' "$notes")
  - set the url and sha256 in $formula, commit and push the tap
EOF
if [ $dry = 1 ]; then echo; echo "Dry run: nothing was changed."; rm -f "$notes"; exit 0; fi
read -r -p "Go ahead? [y/N] " yn
[ "$yn" = y ] || [ "$yn" = Y ] || { echo "Stopped. The commit and tag $tag are local only: undo with 'git tag -d $tag'."; rm -f "$notes"; exit 1; }

step "Pushing and releasing"
git push origin main "$tag"
gh release create "$tag" --repo "$repo" --title "Y2 Sync $version" --notes-file "$notes"
rm -f "$notes"

step "Updating the formula"
url="https://github.com/$repo/archive/refs/tags/$tag.tar.gz"
sha=""
for _ in 1 2 3 4 5; do
  # Hash only a whole download: the hash of nothing also looks like a good one.
  if curl -fsSL "$url" -o "$TMPDIR/y2-sync.tar.gz"; then sha=$(shasum -a 256 "$TMPDIR/y2-sync.tar.gz" | cut -d' ' -f1); break; fi
  sleep 3
done
[ "${#sha}" = 64 ] || die "could not download $url (a private repo can't be fetched this way)"
sed -i '' -e "s|^  url .*|  url \"$url\"|" -e "s|^  sha256 .*|  sha256 \"$sha\"|" -e '/PLACEHOLDER/d' "$formula"
git -C "$tap" add Formula/y2-sync.rb
git -C "$tap" commit -q -m "y2-sync $version"
git -C "$tap" push origin main
echo; echo "Released $tag. Try: brew update && brew upgrade y2-sync"
