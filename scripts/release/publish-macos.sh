#!/bin/bash
set -euo pipefail
tag="v$VERSION"
assets=(
    dist/Aves-Daemon-macos.zip
    dist/Aves-Daemon-windows-x64.zip
    dist/Aves-Daemon-linux-x64.tar.gz
    dist/appcast.xml
)
for asset in "${assets[@]}" dist/notes.md; do test -s "$asset"; done

verify_assets() {
    local release="$1" asset
    for asset in "${assets[@]}"; do
        # Rebuilt archives may differ from an already published, signed download.
        if ! jq -e --arg name "${asset##*/}" --argjson size "$(wc -c < "$asset")" '
            .isDraft as $draft | any(.assets[];
                .name == $name and .state == "uploaded" and .size > 0 and
                (if $draft then .size == $size else true end))
        ' <<< "$release" >/dev/null; then
            echo "Missing or incomplete release asset: $asset" >&2
            exit 1
        fi
    done
}

if git show-ref --verify --quiet "refs/tags/$tag"; then
    if [[ "$(git rev-parse "refs/tags/$tag^{commit}")" != "$GITHUB_SHA" ]]; then
        echo "Tag $tag belongs to another commit." >&2
        exit 1
    fi
fi
if existing=$(gh release view "$tag" --json assets,isDraft,targetCommitish); then
    if [[ "$(jq -r .isDraft <<< "$existing")" == false ]]; then
        verify_assets "$existing"
        echo "$tag is already published."
        exit 0
    fi
    test "$(jq -r .targetCommitish <<< "$existing")" = "$GITHUB_SHA"
else
    gh release create "$tag" --target "$GITHUB_SHA" --title "$tag" --notes-file dist/notes.md --draft
fi

gh release upload "$tag" "${assets[@]}" --clobber
draft=$(gh release view "$tag" --json assets,isDraft,targetCommitish)
jq -e --arg sha "$GITHUB_SHA" '.isDraft and .targetCommitish == $sha' <<< "$draft" >/dev/null
verify_assets "$draft"
current=$(gh api --method GET "repos/$GITHUB_REPOSITORY/contents/apps/macos/version.json" \
    -f ref=main --jq .content | base64 --decode | jq -er .version)
latest=false
if [[ "$current" == "$VERSION" ]]; then latest=true; fi
gh release edit "$tag" --draft=false --latest="$latest"
