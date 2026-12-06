#!/usr/bin/env bash
set -euo pipefail

project=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
packages=${1:?Usage: publish.sh PACKAGE_DIRECTORY PUBLIC_KEY PRIVATE_KEY}
public_key=${2:?Pass the public key file}
private_key=${3:?Pass the private key file}

remote=$(git -C "$project" remote get-url origin)
name=$(git -C "$project" config user.name)
email=$(git -C "$project" config user.email)
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT

# Fetch the existing site so other projects' files are carried forward.
site="$work/site"
git clone --depth=1 --single-branch --branch pages-content "$remote" "$site"
"$project/repository.sh" "$packages" "$site" "$public_key" "$private_key"

touch "$site/.nojekyll"
if [[ ! -e "$site/index.html" ]]; then
    cat >"$site/index.html" <<'HTML'
<!doctype html>
<html lang="en">
<meta charset="utf-8">
<title>Packaged software</title>
<h1>Packaged software</h1>
<p><a href="openssh/dists/stable/InRelease">OpenSSH APT repository</a></p>
</html>
HTML
fi
git -C "$site" add --all
git -C "$site" -c user.name="$name" -c user.email="$email" commit -m "build: refresh OpenSSH APT repository"
git -C "$site" push origin HEAD:refs/heads/pages-content
