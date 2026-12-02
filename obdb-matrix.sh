#!/usr/bin/env bash
# Rebuilds public/data/matrix_data.json in the archive's obdb.community fork,
# the OBDb index the WrenchTime app downloads.
#
# OBDb deleted obdb.community around 2026-11-16 (obdb.community now redirects
# to Pelican, with no downloadable index), so the fork stopped receiving the
# file and new OBDb models went missing from the app. The index is built here
# instead from signalsets/v3/default.json of every repository in the archive
# (obdb-matrix.ts); repositories without one are skipped. Commits only when
# the file changed.
#
# Needs GH_TOKEN with Contents write on obdb.community, curl and bun.
# Usage: obdb-matrix.sh [--dry-run]

set -euo pipefail
cd "$(dirname "$0")"

ARCHIVE_ORG="${ARCHIVE_ORG:-WrenchTime}"
TARGET="$ARCHIVE_ORG/obdb.community"
MATRIX="public/data/matrix_data.json"

DRY_RUN=0
[[ "${1:-}" == "--dry-run" ]] && DRY_RUN=1

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
mkdir "$work/signalsets"

gh api "orgs/$ARCHIVE_ORG/repos" --paginate --jq '.[].name' > "$work/repos.txt"
echo "Reading signalsets of $(wc -l < "$work/repos.txt" | tr -d ' ') repositories"

# A repository without a signalset answers 404 and leaves no file.
export ARCHIVE_ORG work
xargs -P 16 -I {} sh -c \
    'curl -sfL --retry 3 -o "$work/signalsets/{}.json" "https://raw.githubusercontent.com/$ARCHIVE_ORG/{}/HEAD/signalsets/v3/default.json" || rm -f "$work/signalsets/{}.json"' \
    < "$work/repos.txt"

git clone --quiet --depth 1 "https://x-access-token:${GH_TOKEN}@github.com/$TARGET.git" "$work/out"
bun obdb-matrix.ts "$work/signalsets" "$work/out/$MATRIX"

cd "$work/out"
git add -A
if git diff --cached --quiet; then
    echo "OBDb index unchanged"
    exit 0
fi
git diff --cached --stat
if (( DRY_RUN )); then echo "Dry run: not pushed"; exit 0; fi
git -c user.name="WrenchTime archive" -c user.email="mncs.technologies@gmail.com" \
    commit --quiet -m "Rebuild the OBDb index from the archive's signalsets"
git push --quiet origin HEAD
echo "OBDb index published"
