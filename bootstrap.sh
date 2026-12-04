#!/usr/bin/env bash
# =============================================================================
#  bootstrap.sh — first contact of a new server with the CM GitHub repo (owner 2026-12-03, D124)
#
#  Usage (on the server, once):  sudo bash bootstrap.sh [<tag>]
#  The only file copied by hand (How-to 1: scp from the laptop). It:
#    1 makes a read-only deploy key for root (/root/.ssh/cm_deploy, ed25519, no passphrase, 600) - kept if there
#    2 prints its public part and waits while you add it in GitHub: repo Settings -> Deploy keys -> Add deploy key,
#      "Allow write access" NOT ticked
#    3 checks GitHub's host key against the fingerprint GitHub publishes, then the read access
#    4 clones the repo into /opt/cm-src (or fetches if already there) and checks out <tag> (default: newest tag)
#    5 links /usr/local/sbin/cm-server -> /opt/cm-src/ops/server/cm-server
#  Then: sudo cm-server  (the menu) -> 1 Check, 2 Install.
#  Log: /var/log/cm-server/<date>-bootstrap.log. Undo: sudo cm-server uninstall (or rm -rf /opt/cm-src,
#  /usr/local/sbin/cm-server, /root/.ssh/cm_deploy*, and the deploy key in GitHub).
# =============================================================================
set -Eeuo pipefail
REPO="git@github.com:johlem/candidat-management.git"
SRC=/opt/cm-src
KEY=/root/.ssh/cm_deploy
# GitHub's published ed25519 host key fingerprint (docs.github.com "GitHub's SSH key fingerprints")
GH_FP="SHA256:+DiY3wvvV6TuJJhbpZisF/zLDA0zPMSvHdkr4UvCOqU"
TAG="${1:-}"

[[ $EUID -eq 0 ]] || { echo "run it with sudo: sudo bash $0"; exit 1; }
install -d -m 0750 /var/log/cm-server
LOG="/var/log/cm-server/$(date +%Y%m%d-%H%M%S)-bootstrap.log"; : >"$LOG"; chmod 0640 "$LOG"
exec > >(tee -a "$LOG") 2>&1
trap 'echo; echo "# finished: exit $?"; echo "Log for Claude: $LOG"' EXIT
echo "# bootstrap $(date -Is) on $(hostname)"

echo; echo "== 1 tools"
missing=(); for t in git ssh ssh-keygen ssh-keyscan; do command -v "$t" >/dev/null || missing+=("$t"); done
if ((${#missing[@]})); then echo "  installing git and openssh-client"; apt-get update -q && apt-get install -y -q git openssh-client; fi
echo "  ok   git $(git --version | cut -d' ' -f3)"

echo; echo "== 2 deploy key"
install -d -m 0700 /root/.ssh
if [[ -s "$KEY" ]]; then echo "  ok   kept: $KEY"
else ssh-keygen -q -t ed25519 -N "" -C "cm-server $(hostname) deploy key (read-only)" -f "$KEY"; echo "  ok   made: $KEY"; fi
chmod 600 "$KEY"

echo; echo "== 3 GitHub host key"
# SSH goes over port 443 (ssh.github.com, same host keys as github.com): company firewalls often block port 22
# (the first server, 12-03). HostKeyAlias keeps the known_hosts entry under the name github.com.
kh=/root/.ssh/known_hosts; touch "$kh"; chmod 600 "$kh"
if ! ssh-keygen -F github.com -f "$kh" >/dev/null; then
  tmp=$(mktemp); ssh-keyscan -T 20 -p 443 -t ed25519 ssh.github.com 2>/dev/null | sed 's/^\[ssh\.github\.com\]:443/github.com/' >"$tmp"
  fp=$(ssh-keygen -lf "$tmp" 2>/dev/null | awk '{print $2}')
  [[ "$fp" == "$GH_FP" ]] || { echo "  KO   ssh.github.com:443 answered with '${fp:-nothing}', expected $GH_FP: stop (blocked or intercepted?)"; rm -f "$tmp"; exit 1; }
  cat "$tmp" >>"$kh"; rm -f "$tmp"
fi
echo "  ok   github.com ed25519 $GH_FP (port 443)"
# an older run may have left a github.com block without port 443: replaced, never kept (12-03)
touch /root/.ssh/config; sed -i '/^Host github.com$/,/^  IdentitiesOnly yes$/d' /root/.ssh/config
printf 'Host github.com\n  HostName ssh.github.com\n  Port 443\n  HostKeyAlias github.com\n  IdentityFile %s\n  IdentitiesOnly yes\n' "$KEY" >>/root/.ssh/config
chmod 600 /root/.ssh/config

echo; echo "== 4 read access"
until ans="$(ssh -o BatchMode=yes -o ConnectTimeout=20 -T git@github.com 2>&1)"; grep -q "successfully authenticated" <<<"$ans"; do
  echo
  echo "  GitHub answered: ${ans:-nothing}"
  echo "  Add this key in GitHub: github.com/johlem/candidat-management -> Settings -> Deploy keys -> Add deploy key"
  echo "  Title: cm-server $(hostname)     Key: the line below     \"Allow write access\": NOT ticked"
  echo
  cat "$KEY.pub"
  echo
  read -r -p "  Enter when added (q = stop): " r </dev/tty; [[ "$r" == q ]] && exit 1
done
echo "  ok   read access to the repo"

echo; echo "== 5 the code"
if [[ -d "$SRC/.git" ]]; then git -C "$SRC" fetch -q --tags --prune origin; echo "  ok   fetched into $SRC"
else git clone -q "$REPO" "$SRC"; echo "  ok   cloned into $SRC"; fi
[[ -n "$TAG" ]] || TAG=$(git -C "$SRC" tag --list 'v*' --sort=-v:refname | head -1)
[[ -n "$TAG" ]] || { echo "  KO   no version tag in the repo yet (How-to 7: tag on the PGX)"; exit 1; }
git -C "$SRC" -c advice.detachedHead=false checkout -q "$TAG"
echo "  ok   version $TAG ($(git -C "$SRC" rev-parse --short=12 HEAD))"
chmod 0755 "$SRC/ops/server/cm-server"
ln -sfn "$SRC/ops/server/cm-server" /usr/local/sbin/cm-server
echo "  ok   command: cm-server"

echo; echo "Next: sudo cm-server   (menu)  ->  1 Check the server, then 2 Install"
