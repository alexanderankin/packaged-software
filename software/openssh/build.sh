#!/usr/bin/env bash
set -euo pipefail

# Run as root inside an amd64 Ubuntu 24.04 container.
project=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
output=$(realpath -m -- "${1:?Pass an output directory}")
mkdir -p "$output"
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT

dpkg --add-architecture arm64
sed -i '/^Types: deb$/a Architectures: amd64' /etc/apt/sources.list.d/ubuntu.sources
cat >/etc/apt/sources.list.d/arm64.sources <<'SOURCES'
Types: deb
URIs: http://ports.ubuntu.com/ubuntu-ports/
Suites: noble noble-updates noble-security
Components: main universe
Architectures: arm64
Signed-By: /usr/share/keyrings/ubuntu-archive-keyring.gpg
SOURCES

export DEBIAN_FRONTEND=noninteractive
export DEB_BUILD_PROFILES='noudeb pkg.openssh.nognome'
apt-get update
apt-get install -y --no-install-recommends ca-certificates crossbuild-essential-arm64 curl devscripts

count=0
while read -r -u 3 url checksum extra || [[ -n "$url" ]]; do
    [[ -z "$url" || "$url" == \#* ]] && continue
    if [[ ! "$url" =~ ^https://[^[:space:]]+/openssh_[[:alnum:].+~-]+\.dsc$ ||
          ! "$checksum" =~ ^[0-9a-f]{64}$ || -n "$extra" ]]; then
        echo "Invalid OpenSSH source entry: $url" >&2
        exit 1
    fi

    count=$((count + 1))
    mkdir "$work/$count"
    cd "$work/$count"
    dsc=${url##*/}
    curl --fail --silent --show-error --location --proto '=https' --proto-redir '=https' -o "$dsc" "$url"
    printf '%s  %s\n' "$checksum" "$dsc" | sha256sum --check
    # Fetch the artifacts listed by the pinned descriptor, then check the extracted source.
    dget --download-only --allow-unauthenticated "$url"
    printf '%s  %s\n' "$checksum" "$dsc" | sha256sum --check

    for arch in amd64 arm64; do
        build_type=-B
        if [[ "$arch" == amd64 ]]; then
            build_type=-b
        fi
        dpkg-source --require-strong-checksums -x "$dsc" source
        (
            cd source
            if ! grep -q -- '--with-kerberos5' debian/rules; then
                echo 'Choose an Ubuntu source that builds Kerberos into the regular packages.' >&2
                exit 1
            fi
            apt-get build-dep -y --no-install-recommends --host-architecture="$arch" ./
            version=$(dpkg-parsechangelog --show-field Version)
            dch --newversion "${version}+packaged1" --distribution stable 'Build on Ubuntu 24.04 for packaged-software.'
            DEB_BUILD_OPTIONS="${DEB_BUILD_OPTIONS:-} parallel=$(nproc)" dpkg-buildpackage "$build_type" -a"$arch" -us -uc
        )
        for package in openssh-client openssh-server openssh-sftp-server; do
            compgen -G "${package}_*_${arch}.deb" >/dev/null
        done
        for deb in openssh-{client,server,sftp-server,tests,client-gssapi,server-gssapi}_*_{"$arch",all}.deb ssh_*_{"$arch",all}.deb; do
            [[ -f "$deb" ]] || continue
            if [[ -e "$output/$deb" ]]; then
                echo "Duplicate output package: $deb" >&2
                exit 1
            fi
            install -m 0644 -- "$deb" "$output/"
            rm -- "$deb"
        done
        rm -rf source
    done
done 3< "$project/versions.txt"

if ((count == 0)); then
    echo "versions.txt contains no OpenSSH sources" >&2
    exit 1
fi
