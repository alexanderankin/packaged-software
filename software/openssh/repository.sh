#!/usr/bin/env bash
set -euo pipefail

packages=$(realpath -- "${1:?Pass the package directory}")
site=$(realpath -- "${2:?Pass the Pages checkout directory}")
: "${DEBIAN_REPOSITORY_PUBLIC_KEY:?Set the Debian repository public key}"
: "${DEBIAN_REPOSITORY_PRIVATE_KEY:?Set the Debian repository private key}"

work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
export GNUPGHOME="$work/gnupg"
install -d -m 0700 "$GNUPGHOME"
printf '%s\n' "$DEBIAN_REPOSITORY_PUBLIC_KEY" >"$work/provided.asc"
printf '%s\n' "$DEBIAN_REPOSITORY_PRIVATE_KEY" | gpg --batch --import
unset DEBIAN_REPOSITORY_PUBLIC_KEY DEBIAN_REPOSITORY_PRIVATE_KEY
keys=$(gpg --batch --with-colons --list-secret-keys)
mapfile -t fingerprints < <(awk -F: '$1=="sec" { primary=1 } primary && $1=="fpr" { print $10; primary=0 }' <<<"$keys")
if ((${#fingerprints[@]} != 1)); then
    echo 'The signing secret must contain exactly one private key' >&2
    exit 1
fi
fingerprint=${fingerprints[0]}
public_keys=$(gpg --batch --with-colons --show-keys "$work/provided.asc")
public_fingerprints=$(awk -F: '$1=="pub" { primary=1 } primary && $1=="fpr" { print $10; primary=0 }' <<<"$public_keys")
if [[ "$public_fingerprints" != "$fingerprint" ]]; then
    echo 'The public key must match the signing key' >&2
    exit 1
fi
gpg --batch --import "$work/provided.asc"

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
