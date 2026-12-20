# BulutNot · YMH437 Bulut Bilişim Dönem Projesi

Ders notu paylaşım uygulaması. Aynı Flask uygulaması iki şekilde yayımlanır:

| Bölüm | Sağlayıcı | Ne yapıyoruz |
|---|---|---|
| IaaS | Microsoft Azure (Azure for Students) | Sanal sunucuyu, diski, ağı ve tüm yazılım yığınını **biz** kuruyoruz |
| PaaS | Render | Kodu GitHub'a koyuyoruz, sunucuyu, çalışma zamanını ve HTTPS'i **platform** sağlıyor |

```
bulutnot/
├── app/                     Uygulama (her iki ortamda aynı kod)
│   ├── app.py               Flask: web arayüzü + REST API
│   ├── templates/index.html
│   ├── requirements.txt
│   └── Procfile
├── iaas/
│   ├── 1_azure_kaynaklari_olustur.sh   VM + 32 GB veri diski + genel IP + 80. port (Azure CLI)
│   ├── 2_sunucu_kurulumu.sh            Nginx, Python, Gunicorn, systemd, disk bağlama, yedek
│   ├── bulutnot.service                systemd servis tanımı
│   └── nginx_bulutnot.conf             Nginx ters vekil ayarı
└── render.yaml                         PaaS (Render) dağıtım tanımı
```

## Uygulama

| Adres | Yöntem | Ne yapar |
|---|---|---|
| `/` | GET | Web arayüzü: not ekle, ders koduna göre filtrele, sil |
| `/api/saglik` | GET | Çalıştığı ortam, sunucu adı, Python sürümü, not sayısı (sunumda iki ortamı ayırt etmek için) |
| `/api/notlar` | GET | Tüm notlar (`?ders=YMH437` ile filtre) |
| `/api/notlar` | POST | Yeni not (JSON: `ders`, `baslik`, `icerik`) |
| `/api/notlar/<id>` | GET / DELETE | Tek not getir / sil |

Yerelde denemek:

```bash
cd app
python3 -m venv .venv && source .venv/bin/activate
pip install -r requirements.txt
python app.py            # http://localhost:5000
```

---

## Bölüm 1 · IaaS (Azure sanal sunucu)

**Neden bu kaynaklar?** Uygulama hafif (Flask + SQLite), aynı anda birkaç kullanıcı bekleniyor.

| Kaynak | Seçim | Gerekçe |
|---|---|---|
| Sanal sunucu | Standard_B1s (1 vCPU, 1 GiB RAM) | Gunicorn'un 2 işçisi + Nginx 1 GiB'a sığar. Öğrenci aboneliğinde 12 ay ücretsiz |
| İşletim sistemi | Ubuntu 24.04 LTS | Uzun destekli, Python 3.12 hazır geliyor |
| İşletim sistemi diski | 30 GB Standard SSD (varsayılan) | Sistem ve uygulama kodu |
| Veri diski | 32 GB yönetilen disk, `/data` | Veri tabanı ve yedekler sunucu silinse bile ayrı diskte kalır |
| Ağ | Genel IP + NSG: 22 (SSH), 80 (HTTP) | Yalnızca gereken portlar açık |

**Yazılım yığını:** Ubuntu 24.04 → Python 3.12 + venv → Flask uygulaması → Gunicorn (WSGI, 127.0.0.1:8000) → Nginx (ters vekil, 80. port) → SQLite (`/data/bulutnot/bulutnot.db`). Servis `systemd` ile yönetilir, çökerse 3 sn içinde yeniden başlar. Her gece 03:00'te veri tabanı `/data/yedek` altına yedeklenir.

### Adımlar

1. [Azure for Students](https://azure.microsoft.com/free/students) ile okul e-postanızdan kaydolun (kredi kartı istemez).
2. Bu klasörü bir GitHub deposuna yükleyin (2. bölümde de lazım).
3. [portal.azure.com](https://portal.azure.com) → üstteki `>_` simgesi ile **Cloud Shell (Bash)** açın ve:
   ```bash
   git clone https://github.com/<kullanici>/bulutnot.git
   bash bulutnot/iaas/1_azure_kaynaklari_olustur.sh
   ```
   Sonunda sunucunun genel IP'si yazılır.
   *B1s o bölgede yoksa* betikteki `KONUM`'u `northeurope` / `swedencentral` yapın ya da `BOYUT`'u `Standard_B2ats_v2` yapın.
   *Portaldan elle yapmak isterseniz:* Virtual machines → Create → Ubuntu 24.04, B1s, SSH anahtarı, "Disks" sekmesinde "Create and attach a new disk" (32 GB), "Networking"de 22 ve 80 portları.
4. Sunucuya bağlanıp kurulumu çalıştırın:
   ```bash
   ssh azureuser@<IP>
   git clone https://github.com/<kullanici>/bulutnot.git
   sudo bash bulutnot/iaas/2_sunucu_kurulumu.sh
   ```
5. Tarayıcıda `http://<IP>/` açın. Sunumda göstermek için:
   ```bash
   curl http://<IP>/api/saglik
   curl -X POST http://<IP>/api/notlar -H "Content-Type: application/json" \
        -d '{"ders":"YMH437","baslik":"IaaS demo","icerik":"Bu not Azure VM üzerinde kaydedildi"}'
   ```
6. Sunumda gösterilecek kanıtlar (ekran görüntüsü alın): portalda VM ve disk sayfası, `df -h /data`, `systemctl status bulutnot`, `curl` çıktıları, tarayıcıdaki arayüz.
7. Kodu güncellemek: `cd bulutnot && git pull && sudo bash iaas/2_sunucu_kurulumu.sh`
8. **Proje bitince:** `az group delete --name bulutnot-rg --yes` (krediyi bitirmemek için).

---

## Bölüm 2 · PaaS (Render)

**Hazır geliştirme ortamı:** Render, GitHub deposunu okur, Python çalışma zamanını (3.12) kendisi kurar, `pip install` ile derler, `gunicorn` ile başlatır, HTTPS sertifikası ve `*.onrender.com` adresini otomatik verir. Her `git push` yeni bir dağıtım başlatır.

### Adımlar

1. [render.com](https://render.com) → GitHub hesabıyla giriş.
2. **New → Blueprint** → depoyu seçin. Render kökteki `render.yaml`'ı okuyup `bulutnot` web servisini kurar.
   *Elle yapmak isterseniz:* New → Web Service → depo; Root Directory `app`, Build `pip install -r requirements.txt`, Start `gunicorn app:app --bind 0.0.0.0:$PORT`, Instance Type **Free**, ortam değişkeni `PLATFORM_ADI = PaaS - Render`.
3. 2-3 dakika sonra `https://bulutnot-xxxx.onrender.com` adresi çalışır. Aynı `curl` komutlarını bu adresle deneyin.
4. Ekran görüntüsü: servis paneli (Events/Logs), ortam değişkenleri, tarayıcıdaki arayüz, `/api/saglik` yanıtı (platform alanında "PaaS - Render" yazar).

> **Sunumdan önce dikkat:** Ücretsiz Render servisi 15 dakika istek almazsa uyur, ilk istek ~1 dakika sürer. Sunumdan 5 dakika önce adresi bir kez açın.
> **Bilinçli bir fark:** Ücretsiz Render'da disk kalıcı değildir; servis yeniden başlayınca SQLite verisi sıfırlanır. IaaS'ta bu sorunu ayrı veri diskiyle biz çözdük. Kalıcılık için Render'da ücretli "Persistent Disk" veya yönetilen PostgreSQL eklenir. Bu, karşılaştırma slaydının malzemesidir.

---

## IaaS ↔ PaaS karşılaştırması (sunum için)

| Görev | IaaS'ta kim yaptı | PaaS'ta kim yaptı |
|---|---|---|
| Sunucu, CPU/RAM seçimi | Ekip (B1s) | Platform (Free instance) |
| İşletim sistemi kurulumu ve güncellemesi | Ekip (Ubuntu, `apt upgrade`) | Platform |
| Python çalışma zamanı | Ekip (`apt`, `venv`) | Platform (`PYTHON_VERSION`) |
| Uygulama sunucusu | Ekip (Gunicorn + systemd servis) | Ekip yalnızca başlatma komutunu yazdı |
| Web sunucusu / ters vekil | Ekip (Nginx ayarı) | Platform (kendi yük dengeleyicisi) |
| Disk ve veri kalıcılığı | Ekip (32 GB disk, biçimlendirme, fstab, yedek) | Platform (ücretli disk/DB eklentisi gerekir) |
| Güvenlik duvarı | Ekip (NSG, 22/80 portları) | Platform |
| HTTPS sertifikası | Yapılmadı (ek iş: alan adı + Certbot) | Platform, otomatik |
| Dağıtım | `ssh` + `git pull` + betik | `git push` |
| Çökme sonrası yeniden başlatma | Ekip (systemd `Restart=always`) | Platform |
| Günlükler (log) | `journalctl -u bulutnot` | Panelde Logs sekmesi |
| Maliyet / kontrol | Tam kontrol, makine açık kaldıkça ücret | Az kontrol, ücretsiz katmanda uyuma |
