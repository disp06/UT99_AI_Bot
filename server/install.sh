#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
root=/opt/utvix
[[ $EUID = 0 && $(uname -m) = x86_64 && -d /run/systemd/system ]] || { echo "Use sudo on a Debian/Ubuntu amd64 systemd VM."; exit 1; }
[[ ! -e $root && ! -e /etc/systemd/system/vix.service ]] && ! id utvix >/dev/null 2>&1 || { echo "Existing installation or utvix user found. See README."; exit 1; }
sha256sum -c SHA256SUMS
apt-get update
apt-get install -y ca-certificates curl bzip2 libc6-i386 lib32stdc++6 lib32z1 python3
useradd --system --user-group --home-dir "$root" --shell /usr/sbin/nologin utvix
install -d -o utvix -g utvix -m 750 "$root"
install -m 644 configure.py System/VixBot.{u,int} "$root/"
if [[ -f VixMemory.ini ]]; then install -m 600 -o utvix -g utvix VixMemory.ini "$root/"; fi
runuser -u utvix -- bash -se <<'SETUP'
umask 077
cd /opt/utvix
curl --proto '=https' --proto-redir '=https' -fsSL --retry 3 https://raw.githubusercontent.com/mbovijn/ut99-build-tools/c12d08dbb3c3b78227bef713a8be2094e03d1066/src/ut-server-linux-436.tar.gz -o server.tar.gz
curl --proto '=https' --proto-redir '=https' -fsSL --retry 3 https://github.com/OldUnreal/UnrealTournamentPatches/releases/download/v469e/OldUnreal-UTPatch469e-Linux-x86.tar.bz2 -o patch.tar.bz2
tar xzf server.tar.gz --strip-components=1
tar xjf patch.tar.bz2
rm server.tar.gz patch.tar.bz2
cd System
chmod +x ucc-bin
python3 ../configure.py
cp ../VixBot.{u,int} .
if [[ -f ../VixMemory.ini ]]; then mv ../VixMemory.ini .; fi
SETUP
install -m 644 vix.service /etc/systemd/system/vix.service
systemctl daemon-reload
systemctl enable --now vix.service
sleep 8
journalctl -u vix.service -n 40 --no-pager
echo "Show your private join password with sudo grep ^GamePassword= /opt/utvix/System/VixServer.ini"
