#!/usr/bin/env bash
set -euo pipefail

packages=$(realpath -- "${1:?Pass the package directory}")
site=$(realpath -- "${2:?Pass the Pages checkout directory}")
public_key=$(realpath -- "${3:?Pass the public key file}")
private_key=$(realpath -- "${4:?Pass the private key file}")

work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
export GNUPGHOME="$work/gnupg"
install -d -m 0700 "$GNUPGHOME"
gpg --batch --import "$private_key"
keys=$(gpg --batch --with-colons --list-secret-keys)
mapfile -t fingerprints < <(awk -F: '$1=="sec" { primary=1 } primary && $1=="fpr" { print $10; primary=0 }' <<<"$keys")
if ((${#fingerprints[@]} != 1)); then
    echo 'The private key file must contain exactly one private key' >&2
    exit 1
fi
fingerprint=${fingerprints[0]}
public_keys=$(gpg --batch --with-colons --show-keys "$public_key")
public_fingerprints=$(awk -F: '$1=="pub" { primary=1 } primary && $1=="fpr" { print $10; primary=0 }' <<<"$public_keys")
if [[ "$public_fingerprints" != "$fingerprint" ]]; then
    echo 'The public key must match the signing key' >&2
    exit 1
fi
gpg --batch --import "$public_key"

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
