#!/usr/bin/env bash
# BulutNot - IaaS kaynaklarını Azure CLI ile oluşturur.
# Kendi bilgisayarınızda veya Azure Cloud Shell'de (portal.azure.com > >_ simgesi) çalıştırın.
# Ön koşul: "az login" yapılmış ve Azure for Students aboneliği seçili olmalı.
set -euo pipefail

RG="bulutnot-rg"          # Kaynak grubu
KONUM="westeurope"        # Öğrenci aboneliğinde izin verilen bir bölge (hata alırsanız "northeurope" deneyin)
VM="bulutnot-vm"
BOYUT="Standard_B1s"      # 1 vCPU, 1 GiB RAM: Flask + Gunicorn + Nginx + SQLite için yeterli, öğrenci kotasında ücretsiz
IMAJ="Ubuntu2404"         # Ubuntu 24.04 LTS
VERI_DISKI_GB=32          # Ayrı yönetilen disk: veri tabanı ve yedekler burada durur

az group create --name "$RG" --location "$KONUM"

# Sanal sunucu + işletim sistemi diski + 32 GB veri diski + genel IP + ağ güvenlik grubu
az vm create \
  --resource-group "$RG" \
  --name "$VM" \
  --image "$IMAJ" \
  --size "$BOYUT" \
  --admin-username azureuser \
  --generate-ssh-keys \
  --public-ip-sku Standard \
  --storage-sku Standard_LRS \
  --data-disk-sizes-gb "$VERI_DISKI_GB"

# Güvenlik duvarı: HTTP (80) trafiğine izin ver. SSH (22) az vm create ile zaten açılır.
az vm open-port --resource-group "$RG" --name "$VM" --port 80 --priority 1010

IP=$(az vm show -d -g "$RG" -n "$VM" --query publicIps -o tsv)
echo
echo "Sunucu hazır. Genel IP: $IP"
echo "Bağlanmak için:   ssh azureuser@$IP"
echo "Sonraki adım:     sunucuda iaas/2_sunucu_kurulumu.sh betiğini çalıştırın."
echo
echo "Proje bittiğinde ücret/kredi harcamamak için:  az group delete --name $RG --yes"
