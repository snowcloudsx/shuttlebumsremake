#!/bin/sh
# One-time VPS setup (Debian / Ubuntu, run as root from the folder holding the server files):
# the share server as a locked-down systemd service, and Caddy serving the web build + API.
set -eu
cd "$(dirname "$0")"

. /etc/os-release
echo "== $PRETTY_NAME"
export DEBIAN_FRONTEND=noninteractive
apt-get update -q
apt-get install -y -q python3 curl ca-certificates gnupg debian-keyring debian-archive-keyring apt-transport-https sqlite3

if ! command -v caddy >/dev/null 2>&1; then
	if ! apt-get install -y -q caddy 2>/dev/null; then
		curl -1sLf 'https://dl.cloudsmith.io/public/caddy/stable/gpg.key' | gpg --dearmor --yes -o /usr/share/keyrings/caddy-stable-archive-keyring.gpg
		curl -1sLf 'https://dl.cloudsmith.io/public/caddy/stable/debian.deb.txt' > /etc/apt/sources.list.d/caddy-stable.list
		apt-get update -q
		apt-get install -y -q caddy
	fi
fi

id mtbshare >/dev/null 2>&1 || useradd --system --home /opt/mtbshare --shell /usr/sbin/nologin mtbshare
mkdir -p /opt/mtbshare /srv/mtb/web
install -m 644 share_server.py nsfw_check.py /opt/mtbshare/
# nudity check for uploaded pictures (nsfw_check.py): its own Python with onnxruntime + the model.
# Without them the servers still run, with the check off (GET /api/health says nsfw_check: false).
apt-get install -y -q python3-venv
[ -x /opt/mtbshare/venv/bin/python ] || python3 -m venv /opt/mtbshare/venv
/opt/mtbshare/venv/bin/pip install -q --upgrade pip
/opt/mtbshare/venv/bin/pip install -q onnxruntime numpy pillow
NSFW_URL=https://huggingface.co/onnx-community/nsfw_image_detection-ONNX/resolve/main/onnx/model.onnx
NSFW_SHA=a4316a4fb750169ac4fcabaabee1fcbd982b0ee8c0cc63fe3e944954bb9a7d9c
if ! echo "$NSFW_SHA  /opt/mtbshare/nsfw_model.onnx" | sha256sum -c --status 2>/dev/null; then
	curl -sSfL -o /opt/mtbshare/nsfw_model.onnx.part "$NSFW_URL"
	echo "$NSFW_SHA  /opt/mtbshare/nsfw_model.onnx.part" | sha256sum -c --status
	mv /opt/mtbshare/nsfw_model.onnx.part /opt/mtbshare/nsfw_model.onnx
fi
chown -R mtbshare: /opt/mtbshare

# keep an existing admin token across redeploys
TOKEN_FILE=/root/mtbshare_admin_token
[ -s "$TOKEN_FILE" ] || python3 -c "import secrets; print(secrets.token_urlsafe(32))" > "$TOKEN_FILE"
chmod 600 "$TOKEN_FILE"
sed "s|CHANGE_ME_TO_A_LONG_RANDOM_STRING|$(cat "$TOKEN_FILE")|" mtbshare.service > /etc/systemd/system/mtbshare.service
chmod 600 /etc/systemd/system/mtbshare.service

if [ ! -f /srv/mtb/web/index.html ]; then
	printf '<!doctype html><meta charset="utf-8"><title>MTB Sim</title><body style="background:#111;color:#eee;font:20px sans-serif;display:grid;place-items:center;height:100vh">MTB Sim: coming soon</body>\n' > /srv/mtb/web/index.html
fi

install -m 644 Caddyfile /etc/caddy/Caddyfile
caddy validate --config /etc/caddy/Caddyfile --adapter caddyfile

if command -v ufw >/dev/null 2>&1 && ufw status | grep -q active; then
	ufw allow 80/tcp; ufw allow 443/tcp
fi

systemctl daemon-reload
systemctl enable --now mtbshare
systemctl restart mtbshare
systemctl enable caddy
systemctl restart caddy
sleep 2
systemctl --no-pager --lines=5 status mtbshare | head -8
curl -s http://127.0.0.1:8787/api/health; echo
echo "== done"
