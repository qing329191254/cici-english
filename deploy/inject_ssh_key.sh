#!/usr/bin/env bash
# 仅注入本机开发公钥，便于后续 scp/ssh。在 Workbench 执行：
#   bash inject_ssh_key.sh
set -euo pipefail
PUBKEY='ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIIsOrS5B+VDeDlaS7A2+n+lRmzHfZcZVU8o3U3jxJtbz deploy'
mkdir -p /root/.ssh
chmod 700 /root/.ssh
touch /root/.ssh/authorized_keys
chmod 600 /root/.ssh/authorized_keys
grep -qxF "$PUBKEY" /root/.ssh/authorized_keys || echo "$PUBKEY" >> /root/.ssh/authorized_keys
echo "SSH key installed. From your PC: ssh -i ~/.ssh/id_ed25519 root@120.27.15.145"
