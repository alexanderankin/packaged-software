#!/usr/bin/env bash
set -euo pipefail

packages=$(realpath -- "${1:?Pass the package directory}")
site=$(realpath -- "${2:?Pass the Pages checkout directory}")
: "${OPENSSH_APT_SIGNING_KEY:?Set the OpenSSH APT signing key}"

work=$(mktemp -d --tmpdir="$site")
trap 'rm -rf -- "$work"' EXIT
export GNUPGHOME="$work/gnupg"
install -d -m 0700 "$GNUPGHOME"
printf '%s\n' "$OPENSSH_APT_SIGNING_KEY" | gpg --batch --import
unset OPENSSH_APT_SIGNING_KEY
keys=$(gpg --batch --with-colons --list-secret-keys)
mapfile -t fingerprints < <(awk -F: '$1=="sec" { primary=1 } primary && $1=="fpr" { print $10; primary=0 }' <<<"$keys")
if ((${#fingerprints[@]} != 1)); then
    echo 'The signing secret must contain exactly one private key' >&2
    exit 1
fi
fingerprint=${fingerprints[0]}

cd "$work"
mkdir pool
for deb in "$packages"/*.deb; do
    name=${deb##*/}
    previous="$site/openssh/pool/$name"
    if [[ -f "$previous" ]]; then
        # An existing package version must keep the published checksum.
        install -m 0644 "$previous" "pool/$name"
    else
        install -m 0644 "$deb" "pool/$name"
    fi
done

for arch in amd64 arm64; do
    index="dists/stable/main/binary-$arch"
    mkdir -p "$index"
    dpkg-scanpackages --arch "$arch" --multiversion pool >"$index/Packages"
    test -s "$index/Packages"
    gzip -n -k "$index/Packages"
done

apt-ftparchive \
    -o APT::FTPArchive::Release::Origin=packaged-software \
    -o APT::FTPArchive::Release::Label=OpenSSH \
    -o APT::FTPArchive::Release::Suite=stable \
    -o APT::FTPArchive::Release::Codename=stable \
    -o 'APT::FTPArchive::Release::Architectures=amd64 arm64' \
    -o APT::FTPArchive::Release::Components=main \
    release dists/stable >Release
mv Release dists/stable/
gpg --batch --local-user "$fingerprint" --clearsign -o dists/stable/InRelease dists/stable/Release
gpg --batch --local-user "$fingerprint" --armor --detach-sign -o dists/stable/Release.gpg dists/stable/Release
gpg --batch --armor --export "$fingerprint" >openssh.asc

mkdir -p "$site/openssh"
rm -rf -- "$site/openssh/pool" "$site/openssh/dists"
mv pool dists openssh.asc "$site/openssh/"
