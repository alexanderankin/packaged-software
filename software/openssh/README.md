# OpenSSH

This APT repository provides Ubuntu's OpenSSH packages for amd64 and arm64 in
`stable/main`. It uses the `openssh` and `openssh-gssapi` source packages, including
their configuration, package transitions, PAM and systemd integration. The
build runs on amd64 Ubuntu 24.04 and cross-compiles arm64 with the Noble
toolchain and libraries.

Ubuntu 24.04 and Debian 13 are the compatibility targets. Newer releases need
to satisfy the package's shared-library dependencies reported by APT. The
Ubuntu 24.04 build targets glibc 2.39 or later.

As in Ubuntu and Debian, `openssh-client-gssapi` and `openssh-server-gssapi`
provide Kerberos authentication and key exchange. They use the same
`openssh-common` and `openssh-sftp-server` packages as the regular client
and server.
[Ubuntu GSSAPI documentation](https://ubuntu.com/server/docs/how-to/security/openssh-gssapi/)

## Install

Once Pages is deployed, download the repository key, verify its fingerprint
with the publisher, and add the source.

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

For a client-only installation, install `openssh-client`. To use Kerberos, install
`openssh-client-gssapi` and, on servers, `openssh-server-gssapi`. APT handles the
transition from the regular packages using the distribution's package metadata.
When upgrading a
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

Choose a source package for the desired upstream release. The initial entry
uses Ubuntu's packaging of 10.6p2 from the
[OpenSSH packaging guide](https://github.com/alexanderankin/side-projects/tree/main/misc/projects/packaging/openssh-ubuntu).
For releases with split GSSAPI packages, keep both source rows on the same
upstream version so the variants have compatible dependencies.
Each source package must build against Ubuntu 24.04. CI builds both
architectures and checks amd64 upgrades on Ubuntu 24.04 and Debian 13 before
publishing. Published package versions retain the Ubuntu epoch and revision
and append `+packaged1`. If you change the packaging of a published version,
bump that suffix in the build script so package contents have a new version.

Removing a row removes that version from the next published package indexes
and pool. Installed copies remain installed.

## Set up Pages publishing

1. Under **Settings → Pages**, select **GitHub Actions** as the source.
2. In **Settings → Secrets and variables → Actions**, save the ASCII-armored
   key pair as `DEBIAN_REPOSITORY_PUBLIC_KEY` and
   `DEBIAN_REPOSITORY_PRIVATE_KEY`. CI publishes the public key and signs the
   indexes with the private key, which must be usable without an interactive
   passphrase prompt. Record the fingerprint for installation.
3. Push the workflow and project to the default branch. Subsequent project
   changes on that branch publish automatically.

The workflow fetches the entire previous site from the `pages-content` branch
before updating `openssh/`. It saves the full tree there and deploys that tree.
Other projects can publish to their own site paths using the same content
branch and the `github-pages-publish` concurrency group. If migrating an
already-published Pages site, seed `pages-content` with its complete deployed
tree before the first run.
