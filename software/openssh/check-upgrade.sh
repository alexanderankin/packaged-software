#!/usr/bin/env bash
set -euo pipefail

# Run in a disposable Ubuntu or Debian container with the amd64 packages mounted.
server=${1:?Pass the server package filename}
server_package=$(dpkg-deb -f "$server" Package)
variant=${server_package#openssh-server}
version=${server##*/}
version=${version#"${server_package}_"}
version=${version%_amd64.deb}
export DEBIAN_FRONTEND=noninteractive
apt-get update
apt-get install -y --no-install-recommends openssh-server openssl

work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
install -d /etc/ssh/sshd_config.d
printf 'MaxAuthTries 3\n' >/etc/ssh/sshd_config.d/99-package-check.conf
sha256sum /etc/ssh/ssh_host_* /etc/ssh/sshd_config.d/99-package-check.conf >"$work/ssh.sha256"

packages=(
    "$server"
    "/packages/openssh-client${variant}_${version}_amd64.deb"
    "/packages/openssh-sftp-server_${version}_amd64.deb"
)
for deb in "/packages/openssh-common_${version}_amd64.deb" "/packages/ssh_${version}_"{amd64,all}.deb; do
    [[ -f "$deb" ]] && packages+=("$deb")
done
apt-get install -y --no-install-recommends -- "${packages[@]}"
sha256sum --check "$work/ssh.sha256"
test "$(dpkg-query -W -f='${Version}' "$server_package")" = "$(dpkg-deb -f "$server" Version)"
test -f /usr/lib/systemd/system/ssh.socket
test -u /usr/lib/openssh/ssh-keysign
install -d -m 0755 /run/sshd
/usr/sbin/sshd -t
effective_config=$(/usr/sbin/sshd -T)
grep -ix "MaxAuthTries 3" <<<"$effective_config"
if [[ "$variant" == -gssapi ]]; then
    gssapi_config=$(/usr/sbin/sshd -T -o GSSAPIAuthentication=yes -o GSSAPIKeyExchange=yes)
    grep -ix 'GSSAPIAuthentication yes' <<<"$gssapi_config"
    grep -ix 'GSSAPIKeyExchange yes' <<<"$gssapi_config"
fi

ssh-keygen -q -t ed25519 -N '' -f "$work/key"
user=openssh-check
password=$(openssl rand -hex 24)
password_hash=$(openssl passwd -6 "$password")
useradd -m -p "$password_hash" "$user"
install -d -m 0700 -o "$user" "/home/$user/.ssh"
install -m 0600 -o "$user" "$work/key.pub" "/home/$user/.ssh/authorized_keys"
printf 'OpenSSH package check\n' >"/home/$user/payload"
printf 'get payload %s\n' "$work/download" >"$work/batch"
ssh_options=(
    -o BatchMode=yes -o IdentitiesOnly=yes -i "$work/key"
    -o StrictHostKeyChecking=accept-new -o "UserKnownHostsFile=$work/known_hosts"
)
# This daemon listens on loopback inside the disposable container.
/usr/sbin/sshd -E "$work/sshd.log" -o ListenAddress=127.0.0.1 -p 2222 \
    -o PasswordAuthentication=no -o "PidFile=$work/sshd.pid"
if ! ssh "${ssh_options[@]}" -p 2222 "$user@127.0.0.1" true ||
   ! sftp "${ssh_options[@]}" -P 2222 -b "$work/batch" "$user@127.0.0.1"; then
    cat "$work/sshd.log" >&2
    exit 1
fi
cmp "/home/$user/payload" "$work/download"
