# OpenSSH

This APT repository provides Ubuntu's OpenSSH packages for amd64 and arm64 in
`stable/main`. It uses Ubuntu’s single `openssh` source package, including
their configuration, package transitions, PAM and systemd integration. The
build runs on amd64 Ubuntu 24.04 and cross-compiles arm64 with the Noble
toolchain and libraries.

Ubuntu 24.04 and Debian 13 are the compatibility targets. Newer releases need
to satisfy the package's shared-library dependencies reported by APT. The
Ubuntu 24.04 build targets glibc 2.39 or later.

Kerberos authentication and GSSAPI key exchange are built into `openssh-client`
and `openssh-server`, as in Ubuntu 24.04 and 26.04. The Ubuntu 26.04 source
also builds architecture-independent `-gssapi` transition packages. Use the
distribution package for the optional GNOME askpass helper.

## Install

Once Pages is deployed, download the repository key, verify its fingerprint
with the publisher, and add the source. If Pages is unavailable, set `base` to
`https://raw.githubusercontent.com/alexanderankin/packaged-software/pages-content/openssh`
to install from the same signed files.

```sh
base=https://alexanderankin.github.io/packaged-software/openssh
curl -fsSLo openssh.asc "$base/openssh.asc"
gpg --show-keys --fingerprint openssh.asc
sudo install -d -m 0755 /etc/apt/keyrings
sudo install -m 0644 openssh.asc /etc/apt/keyrings/packaged-openssh.asc

printf '%s\n' \
    'Types: deb' \
    "URIs: $base" \
    'Suites: stable' \
    'Components: main' \
    'Architectures: amd64 arm64' \
    'Signed-By: /etc/apt/keyrings/packaged-openssh.asc' |
    sudo tee /etc/apt/sources.list.d/packaged-openssh.sources >/dev/null

sudo apt update
apt policy openssh-client openssh-server
sudo apt install openssh-client openssh-server openssh-sftp-server
```

For a client-only installation, install `openssh-client`. When upgrading a
remote server, keep a session open and check a fresh login before closing it.
APT selects the highest eligible version by default. To install a specific
retained version, use `apt list -a openssh-server` to find the full version and
pass `package=version` for the matching OpenSSH packages.

## Change the published versions

Edit [versions.txt](versions.txt). Each row contains a full HTTPS URL to an
Ubuntu OpenSSH source descriptor and the SHA-256 of that descriptor. Use a
[dated Ubuntu snapshot](https://snapshot.ubuntu.com/) URL so the descriptor and
its source archives remain available together. The descriptor's strong
checksums cover the source archives. Comments start with `#`.

The initial source is Ubuntu 26.04’s OpenSSH 10.2p1 package. Choose source
versions that enable Kerberos in the regular packages.
Each source package must build against Ubuntu 24.04. Published package versions retain the Ubuntu epoch and revision
and append `+packaged1`. If you change the packaging of a published version,
bump that suffix in the build script so package contents have a new version.

Removing a row removes that version from the next published package indexes
and pool. Installed copies remain installed.

## Build and publish locally

In GitHub **Settings → Pages**, choose **Deploy from a branch** and select
`pages-content` and `/ (root)`. Pages serves the static files pushed there.

From the source checkout, build into a fresh directory using Docker on amd64.

```sh
packages=$(mktemp -d)
docker run --rm --platform linux/amd64 \
    -e DEBFULLNAME=packaged-software \
    -e DEBEMAIL=packaged-software@users.noreply.github.com \
    -v "$PWD/software/openssh:/project:ro" -v "$packages:/out" \
    ubuntu:24.04 /project/build.sh /out
```

Run the amd64 upgrade checks in disposable containers.

```sh
for server in "$packages"/openssh-server_*_amd64.deb; do
    for image in ubuntu:24.04 debian:13; do
        docker run --rm --platform linux/amd64 \
            -v "$PWD/software/openssh:/project:ro" -v "$packages:/packages:ro" \
            "$image" /project/check-upgrade.sh "/packages/${server##*/}" || exit 1
    done
done
```

Install the local indexing tools with `sudo apt install apt-utils dpkg-dev gnupg`.
Then publish with the local signing keys. Git must be configured with your
name and verified GitHub email, and `origin` must allow pushes.

```sh
software/openssh/publish.sh "$packages" .idea/public.asc .idea/private.asc
```

The publisher clones the complete `pages-content` branch, refreshes the OpenSSH
indexes and package pool, and pushes a normal fast-forward commit. Other
projects keep their files. The private key stays local.
