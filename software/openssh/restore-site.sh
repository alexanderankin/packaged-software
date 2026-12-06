#!/usr/bin/env bash
set -euo pipefail

site=${1:?Pass a destination directory}
object_format=$(git rev-parse --show-object-format)
git init --object-format="$object_format" --initial-branch=pages-content "$site"
cd "$site"
git remote add origin "${GITHUB_SERVER_URL}/${GITHUB_REPOSITORY}.git"

if git ls-remote --exit-code --heads origin refs/heads/pages-content; then
    git fetch --depth=1 origin refs/heads/pages-content
    git reset --hard FETCH_HEAD
else
    status=$?
    if ((status != 2)); then
        exit "$status"
    fi
    # A new site can start empty. An existing deployment needs its full tree.
    deployments=$(gh api --paginate "repos/$GITHUB_REPOSITORY/deployments?environment=github-pages" --jq '.[].id')
    for deployment in $deployments; do
        published=$(gh api --paginate "repos/$GITHUB_REPOSITORY/deployments/$deployment/statuses" \
            --jq '.[] | select(.state == "success") | .id')
        if [[ -n "$published" ]]; then
            echo 'Seed pages-content with the existing site before publishing a replacement.' >&2
            exit 1
        fi
    done
fi
