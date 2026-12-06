#!/usr/bin/env bash
set -euo pipefail

# Run in a disposable Ubuntu or Debian container with the amd64 packages mounted.
version=${1:?Pass the package filename version, without the Debian epoch}
export DEBIAN_FRONTEND=noninteractive
apt-get update
apt-get install -y --no-install-recommends openssh-server

work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
install -d /etc/ssh/sshd_config.d
printf 'MaxAuthTries 3\n' >/etc/ssh/sshd_config.d/99-package-check.conf
sha256sum /etc/ssh/ssh_host_* /etc/ssh/sshd_config.d/99-package-check.conf >"$work/ssh.sha256"

server="/packages/openssh-server_${version}_amd64.deb"
packages=(
    "$server"
    "/packages/openssh-client_${version}_amd64.deb"
    "/packages/openssh-sftp-server_${version}_amd64.deb"
)
for deb in "/packages/openssh-common_${version}_amd64.deb" "/packages/ssh_${version}_"{amd64,all}.deb; do
    [[ -f "$deb" ]] && packages+=("$deb")
done
apt-get install -y --no-install-recommends -- "${packages[@]}"
sha256sum --check "$work/ssh.sha256"
test "$(dpkg-query -W -f='${Version}' openssh-server)" = "$(dpkg-deb -f "$server" Version)"
test -f /usr/lib/systemd/system/ssh.socket
test -u /usr/lib/openssh/ssh-keysign
install -d -m 0755 /run/sshd
/usr/sbin/sshd -t
effective_config=$(/usr/sbin/sshd -T)
[[ "$effective_config" == *$'\nmaxauthtries 3\n'* ]]

ssh-keygen -q -t ed25519 -N '' -f "$work/key"
printf 'OpenSSH package check\n' >"$work/payload"
printf 'get %s %s\n' "$work/payload" "$work/download" >"$work/batch"
ssh_options=(
    -o BatchMode=yes -o IdentitiesOnly=yes -i "$work/key"
    -o StrictHostKeyChecking=accept-new -o "UserKnownHostsFile=$work/known_hosts"
)
# This daemon listens on loopback inside the disposable container.
/usr/sbin/sshd -o ListenAddress=127.0.0.1 -p 2222 -o PermitRootLogin=prohibit-password \
    -o "AuthorizedKeysFile=$work/key.pub" -o "PidFile=$work/sshd.pid"
ssh "${ssh_options[@]}" -p 2222 root@127.0.0.1 true
sftp "${ssh_options[@]}" -P 2222 -b "$work/batch" root@127.0.0.1
cmp "$work/payload" "$work/download"
