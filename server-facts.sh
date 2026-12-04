#!/usr/bin/env bash
# server-facts.sh — read-only facts about the Linux server that will receive Candidate Management
# (owner-todo Decide #19, docs/cm-server-install-plan.md §6, guide docs/howto/cm-server-facts.md).
#
# Run it ON THE SERVER as your normal account:   bash server-facts.sh > server-facts.txt
# then bring server-facts.txt back and give it to Claude. It changes nothing: no install, no write outside the
# current folder's output, no sudo password asked (sudo is only probed with -n). It contacts three public
# addresses with a HEAD request (Hetzner, Debian/Ubuntu mirror, Docker Hub) to see what the server can reach.
# No secret is printed: environment proxy values are shown with any user:password part replaced by ***.
set -u
LC_ALL=C; export LC_ALL
sec() { printf '\n== %s\n' "$1"; }
have() { command -v "$1" >/dev/null 2>&1; }
run() { "$@" 2>&1 | sed 's/^/  /'; }

echo "# server-facts $(date -Is)"

sec "1 machine"
echo "  arch: $(uname -m)   kernel: $(uname -r)"
grep -m2 -E '^(PRETTY_NAME|VERSION_ID)=' /etc/os-release 2>/dev/null | sed 's/^/  /'
have systemd-detect-virt && echo "  virtualisation: $(systemd-detect-virt 2>/dev/null)"
echo "  cores: $(nproc)"
grep -m1 'model name' /proc/cpuinfo 2>/dev/null | sed 's/^/  /'
grep -o -m1 -w 'avx2\|avx512f' /proc/cpuinfo 2>/dev/null | sort -u | tr '\n' ' ' | sed 's/^/  cpu flags: /'; echo
run free -g
if have lspci; then lspci 2>/dev/null | grep -i -E 'vga|3d|nvidia' | sed 's/^/  gpu: /' || echo "  gpu: none listed"
else echo "  gpu: lspci not installed"; fi
have nvidia-smi && run nvidia-smi --query-gpu=name,memory.total,driver_version --format=csv,noheader
[ -e /dev/tpm0 ] || [ -e /dev/tpmrm0 ] && echo "  tpm: present" || echo "  tpm: none"

sec "2 disks"
df -h / /var /srv /home /opt 2>/dev/null | awk '!seen[$NF]++' | sed 's/^/  /'
lsblk -o NAME,SIZE,TYPE,FSTYPE,MOUNTPOINT 2>&1 | grep -v squashfs | sed 's/^/  /'
echo "  (TYPE crypt = an encrypted disk)"

sec "3 account and rights"
echo "  user: $(id -un)   groups: $(id -Gn)"
if sudo -n true 2>/dev/null; then echo "  sudo: yes, without password"
elif sudo -n -l >/dev/null 2>&1; then echo "  sudo: listed, password needed"
else echo "  sudo: needs a password or is not allowed (probe -n only; try 'sudo -v' yourself)"; fi
echo "  other people logged in now: $(who | awk '{print $1}' | sort -u | grep -vx "$(id -un)" | tr '\n' ' ')"
echo "  accounts with a login shell: $(awk -F: '$3>=1000 && $7 !~ /nologin|false/ {print $1}' /etc/passwd | tr '\n' ' ')"

sec "4 software already there"
for c in docker podman containerd ollama python3 curl wget git age restic tpm2_getcap cryptsetup ufw; do
  if have "$c"; then echo "  $c: $(command -v "$c")"; else echo "  $c: -"; fi; done
have docker && { run docker --version; run docker compose version; docker info >/dev/null 2>&1 \
  && echo "  docker: usable by this account" || echo "  docker: not usable by this account (group or sudo)"; }
have systemctl && echo "  systemd: $(systemctl --version | head -1)"
have aa-enabled && echo "  apparmor: $(aa-enabled 2>&1)"
have getenforce && echo "  selinux: $(getenforce 2>&1)"

sec "5 network: what the server can reach"
env | grep -i -E '^(https?|no|all)_proxy=' | sed -E 's#//[^/@]*@#//***@#; s/^/  env /' || echo "  no proxy in the environment"
grep -h -i proxy /etc/apt/apt.conf /etc/apt/apt.conf.d/* 2>/dev/null | sed -E 's#//[^/@]*@#//***@#; s/^/  apt /'
grep -E '^(nameserver|search)' /etc/resolv.conf 2>/dev/null | sed 's/^/  dns /'
if have curl; then
  for u in https://www.hetzner.com https://deb.debian.org https://archive.ubuntu.com https://registry-1.docker.io/v2/; do
    code=$(curl -sS -o /dev/null -m 10 -I -w '%{http_code}' "$u" 2>/dev/null) || code="no answer"
    echo "  $u -> $code"; done
  echo "  (200/301/302/401 = reachable; 000 or no answer = blocked or a proxy is needed)"
else echo "  curl missing: cannot test"; fi
have timedatectl && timedatectl 2>/dev/null | grep -E 'Time zone|synchronized' | sed 's/^/  /'

sec "6 ports already in use (the app needs 8093 on 127.0.0.1 by default)"
have ss && ss -ltnH 2>/dev/null | awk '{print "  "$4}' | sort -u | head -30

sec "7 firewall and SSH (read-only views)"
if have ufw; then
  if out=$(sudo -n ufw status 2>/dev/null); then echo "$out" | sed 's/^/  ufw /'; else echo "  ufw: status needs sudo"; fi
fi
grep -h -E '^\s*(PasswordAuthentication|PermitRootLogin|AllowUsers|AllowGroups|AllowTcpForwarding)' \
  /etc/ssh/sshd_config /etc/ssh/sshd_config.d/*.conf 2>/dev/null | sed 's/^/  sshd /'

echo; echo "# end. Also tell Claude: which data goes on this server, who opens the screens and from where,"
echo "# who else administers it, the company's backup place, and any rule of the IT team (Docker allowed? outside access?)."
