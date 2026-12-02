#!/usr/bin/env bash
# Rebuilds public/data/matrix_data.json in the archive's obdb.community fork,
# the OBDb index the WrenchTime app downloads.
#
# OBDb deleted obdb.community around 2026-11-16 (obdb.community now redirects
# to Pelican, with no downloadable index), so the fork stopped receiving the
# file and new OBDb models went missing from the app. The index is built here
# instead from signalsets/v3/default.json of every repository in the archive
# (obdb-matrix.ts); repositories without one are skipped. Commits only when
# the file changed, and refuses (failing the run) when the index would lose
# more than 5% of its repositories or signals, unless ACCEPT_SHRINK=1.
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
# "<signals> <repositories>" of a matrix file, 0 0 when there is none.
counts() {
    [[ -f "$1" ]] || { echo "0 0"; return; }
    bun -e "const rows = await Bun.file('$1').json(); console.log(rows.length, new Set(rows.map((r) => r.make + '-' + r.model)).size)"
}
read -r old_signals old_repos < <(counts "$work/out/$MATRIX")
bun obdb-matrix.ts "$work/signalsets" "$work/out/$MATRIX"
read -r new_signals new_repos < <(counts "$work/out/$MATRIX")
if [[ "${ACCEPT_SHRINK:-0}" != 1 ]] &&
    (( new_signals * 100 < old_signals * 95 || new_repos * 100 < old_repos * 95 )); then
    echo "OBDb index NOT published: $old_repos -> $new_repos repositories, $old_signals -> $new_signals signals (more than 5% lost; rerun with ACCEPT_SHRINK=1 once checked)" >&2
    exit 1
fi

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
