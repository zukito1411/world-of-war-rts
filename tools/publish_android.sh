#!/usr/bin/env bash
set -euo pipefail

: "${GITHUB_REPOSITORY:?Set GITHUB_REPOSITORY}"
: "${GITHUB_SHA:?Set GITHUB_SHA}"
: "${GITHUB_RUN_NUMBER:?Set GITHUB_RUN_NUMBER}"
[[ "$GITHUB_RUN_NUMBER" =~ ^[0-9]+$ ]]
[[ "$GITHUB_SHA" =~ ^[0-9a-f]{40}$ ]]
apk="${1:?Pass a verified release APK}"
[[ -f "$apk" ]]
marker='<!-- world-of-war:managed-android-v1 -->'
pattern='^android-v1\.1\.[0-9]+$'
tag="android-v1.1.$GITHUB_RUN_NUMBER"

published() {
  gh api --paginate --slurp "repos/$GITHUB_REPOSITORY/releases?per_page=100" |
    jq --arg pattern "$pattern" --arg marker "$marker" '
      [ .[][] | select(.draft == false and .prerelease == false)
        | select(.tag_name | test($pattern))
        | select((.body // "") | contains($marker))
        | select(any(.assets[]?; .name == "World-of-War-RTS.apk"))
        | . + {build: (.tag_name | split(".") | last | tonumber)} ]
      | sort_by(.build,.id) | reverse'
}

existing="$(published)"
# A rerun of an older workflow should not re-publish an APK that already aged out.
if jq -e --argjson version "$GITHUB_RUN_NUMBER" 'any(.[4:][]; .build > $version)' <<< "$existing" >/dev/null; then
  printf 'Build %s is older than the retained Android releases.\n' "$GITHUB_RUN_NUMBER"
  exit 0
fi

if gh release view "$tag" --repo "$GITHUB_REPOSITORY" --json body --jq ".body | contains(\"$marker\")" > "${RUNNER_TEMP:-/tmp}/wow-existing-release"; then
  if ! grep -qx 'true' "${RUNNER_TEMP:-/tmp}/wow-existing-release"; then
    printf 'A release already uses this tag outside the Android workflow.\n' >&2
    exit 1
  fi
  gh release upload "$tag" "$apk#World-of-War-RTS.apk" --clobber --repo "$GITHUB_REPOSITORY"
else
  gh release create "$tag" "$apk#World-of-War-RTS.apk" \
    --target "$GITHUB_SHA" --title "World of War RTS 1.1.$GITHUB_RUN_NUMBER" \
    --notes "$marker
Android ARM64 build from $GITHUB_SHA." --latest=false --repo "$GITHUB_REPOSITORY"
fi

versions="$(published)"
while IFS=$'\t' read -r id expired; do
  [[ "$id" =~ ^[0-9]+$ && "$expired" =~ $pattern ]]
  # Recheck ownership before removing the release and its attached APK.
  gh api "repos/$GITHUB_REPOSITORY/releases/$id" |
    jq -e --arg tag "$expired" --arg marker "$marker" '.draft == false and .tag_name == $tag and ((.body // "") | contains($marker))' >/dev/null
  gh api --method DELETE "repos/$GITHUB_REPOSITORY/releases/$id" --silent
  printf 'Removed automated Android release %s\n' "$expired"
done < <(jq -r '.[5:][] | [.id, .tag_name] | @tsv' <<< "$versions")

latest="$(published | jq -r '.[0].tag_name // empty')"
if [[ "$latest" =~ $pattern ]]; then
  gh release edit "$latest" --latest --repo "$GITHUB_REPOSITORY"
fi
