#!/usr/bin/env bash
# BulutNot - Ubuntu 24.04 sanal sunucuda yazılım yığınını kurar.
#   Nginx (ters vekil, 80. port) -> Gunicorn (WSGI, 127.0.0.1:8000) -> Flask uygulaması -> SQLite (/data veri diski)
# Kullanım (sunucuda):  sudo bash 2_sunucu_kurulumu.sh
# Uygulama dosyaları bu betikle aynı depodan, ../app klasöründen kopyalanır.
set -euo pipefail

if [[ $EUID -ne 0 ]]; then echo "sudo ile çalıştırın"; exit 1; fi

BETIK_DIZINI="$(cd "$(dirname "$0")" && pwd)"
KAYNAK="$BETIK_DIZINI/../app"
UYG_DIZINI="/opt/bulutnot"
VERI_DIZINI="/data"
KULLANICI="bulutnot"

echo "==> 1/6 Paketler kuruluyor (Nginx, Python, sqlite3)"
apt-get update -y
DEBIAN_FRONTEND=noninteractive apt-get install -y nginx python3-venv python3-pip sqlite3 rsync

echo "==> 2/6 Veri diski bağlanıyor ($VERI_DIZINI)"
# Azure, ek veri diskini /dev/disk/azure/scsi1/lun0 adıyla gösterir.
DISK="/dev/disk/azure/scsi1/lun0"
if [[ ! -e "$DISK" ]]; then
  # Diğer sağlayıcılar / eski imajlar için: bağlı olmayan ilk boş diski bul
  DISK="/dev/$(lsblk -ndo NAME,TYPE,MOUNTPOINT | awk '$2=="disk" && $3=="" {print $1}' | while read d; do
           [[ -z "$(lsblk -no NAME /dev/$d | tail -n +2)" ]] && echo "$d" && break; done)"
fi
DISK="$(readlink -f "$DISK")"
if [[ "$DISK" == "/dev" || ! -b "$DISK" ]]; then
  echo "Boş veri diski bulunamadı. Portaldan sunucuya bir veri diski ekleyip tekrar deneyin."; exit 1
fi
if ! mountpoint -q "$VERI_DIZINI"; then
  if ! blkid "$DISK" >/dev/null 2>&1; then
    echo "    $DISK boş, ext4 ile biçimlendiriliyor"
    mkfs.ext4 -F -L bulutveri "$DISK"
  fi
  mkdir -p "$VERI_DIZINI"
  UUID=$(blkid -s UUID -o value "$DISK")
  grep -q "$UUID" /etc/fstab || echo "UUID=$UUID $VERI_DIZINI ext4 defaults,nofail 0 2" >> /etc/fstab
  mount "$VERI_DIZINI"
fi
df -h "$VERI_DIZINI"

echo "==> 3/6 Uygulama kullanıcısı ve dosyaları"
id "$KULLANICI" >/dev/null 2>&1 || useradd --system --home "$UYG_DIZINI" --shell /usr/sbin/nologin "$KULLANICI"
mkdir -p "$UYG_DIZINI" "$VERI_DIZINI/bulutnot" "$VERI_DIZINI/yedek"
rsync -a --delete --exclude data --exclude __pycache__ "$KAYNAK"/ "$UYG_DIZINI"/app/
chown -R "$KULLANICI":"$KULLANICI" "$UYG_DIZINI" "$VERI_DIZINI/bulutnot" "$VERI_DIZINI/yedek"

echo "==> 4/6 Python sanal ortamı ve bağımlılıklar"
sudo -u "$KULLANICI" python3 -m venv "$UYG_DIZINI/venv"
sudo -u "$KULLANICI" "$UYG_DIZINI/venv/bin/pip" install --upgrade pip -q
sudo -u "$KULLANICI" "$UYG_DIZINI/venv/bin/pip" install -r "$UYG_DIZINI/app/requirements.txt" -q

echo "==> 5/6 systemd servisi (Gunicorn)"
install -m 644 "$BETIK_DIZINI/bulutnot.service" /etc/systemd/system/bulutnot.service
systemctl daemon-reload
systemctl enable --now bulutnot
systemctl restart bulutnot

echo "==> 6/6 Nginx ters vekil + günlük yedek"
install -m 644 "$BETIK_DIZINI/nginx_bulutnot.conf" /etc/nginx/sites-available/bulutnot
ln -sf /etc/nginx/sites-available/bulutnot /etc/nginx/sites-enabled/bulutnot
rm -f /etc/nginx/sites-enabled/default
nginx -t
systemctl reload nginx
# Her gece 03:00'te veri tabanının tutarlı bir kopyasını veri diskine al, 7 günden eskileri sil
cat > /etc/cron.d/bulutnot-yedek <<'CRON'
0 3 * * * bulutnot sqlite3 /data/bulutnot/bulutnot.db ".backup /data/yedek/bulutnot-$(date +\%F).db" && find /data/yedek -name '*.db' -mtime +7 -delete
CRON

sleep 2
echo
echo "Kurulum tamam. Yerel kontrol:"
curl -s http://127.0.0.1/api/saglik; echo
echo "Tarayıcıdan: http://$(curl -s -4 ifconfig.me 2>/dev/null || hostname -I | awk '{print $1}')/"
