#!/bin/bash
set -euo pipefail

echo "🚀 PostgreSQL Kurulumu Başlıyor..."

# =========================
# AYARLAR
# =========================
ALLOW_CIDR="${ALLOW_CIDR:-0.0.0.0/0}"   # PROD: "x.x.x.x/32" gibi daralt
APP_USER="${APP_USER:-appuser}"
APP_DB="${APP_DB:-appdb}"

# Otomatik şifre (istersen APP_PASS env ile override edebilirsin)
APP_PASS="${APP_PASS:-}"

# Sabit 4GB tuning
RAM_PROFILE_GB=4

# =========================
# SİSTEM HAZIRLIK
# =========================
apt update && apt upgrade -y
apt install -y curl ca-certificates gnupg lsb-release openssl

# Şifre üret (env ile verilmediyse)
if [[ -z "${APP_PASS}" ]]; then
  # 24 byte -> base64; sonrasında bazı karakterleri temizleyip uzatıyoruz
  APP_PASS="$(openssl rand -base64 24 | tr -d '\n' | tr -d '/+=' | cut -c1-24)"
fi

# =========================
# PGDG REPO EKLE (16/18 için)
# =========================
install -d /etc/apt/keyrings
curl -fsSL https://www.postgresql.org/media/keys/ACCC4CF8.asc \
  | gpg --dearmor -o /etc/apt/keyrings/postgresql.gpg

echo "deb [signed-by=/etc/apt/keyrings/postgresql.gpg] http://apt.postgresql.org/pub/repos/apt $(lsb_release -cs)-pgdg main" \
  > /etc/apt/sources.list.d/pgdg.list

apt update

# =========================
# POSTGRES KUR: 18 dene, olmazsa 16
# =========================
PG_VER=""
if apt install -y postgresql-18 postgresql-contrib-18; then
  PG_VER=18
  echo "✅ PostgreSQL 18 kuruldu."
else
  echo "⚠️ PostgreSQL 18 kurulamadı, 16 deneniyor..."
  apt install -y postgresql-16 postgresql-contrib-16
  PG_VER=16
  echo "✅ PostgreSQL 16 kuruldu."
fi

# =========================
# TUNING (ALTER SYSTEM) - 4GB PROFİL
# =========================
psql_as_postgres() { sudo -u postgres psql -v ON_ERROR_STOP=1 -tAc "$1"; }

echo "🔧 PostgreSQL optimize ediliyor (4GB profil)..."

# Bağlantı + güvenlik
psql_as_postgres "ALTER SYSTEM SET listen_addresses = '*';"
psql_as_postgres "ALTER SYSTEM SET password_encryption = 'scram-sha-256';"

# 4GB RAM ayarları (genel/OLTP ağırlıklı dengeli)
psql_as_postgres "ALTER SYSTEM SET shared_buffers = '1GB';"
psql_as_postgres "ALTER SYSTEM SET effective_cache_size = '3GB';"
psql_as_postgres "ALTER SYSTEM SET work_mem = '16MB';"
psql_as_postgres "ALTER SYSTEM SET maintenance_work_mem = '256MB';"
psql_as_postgres "ALTER SYSTEM SET wal_buffers = '16MB';"
psql_as_postgres "ALTER SYSTEM SET max_connections = '80';"
psql_as_postgres "ALTER SYSTEM SET max_worker_processes = '4';"
psql_as_postgres "ALTER SYSTEM SET max_parallel_workers = '4';"
psql_as_postgres "ALTER SYSTEM SET max_parallel_workers_per_gather = '2';"
psql_as_postgres "ALTER SYSTEM SET random_page_cost = '1.1';"
psql_as_postgres "ALTER SYSTEM SET effective_io_concurrency = '200';"

# Autovacuum
psql_as_postgres "ALTER SYSTEM SET autovacuum = 'on';"
psql_as_postgres "ALTER SYSTEM SET autovacuum_naptime = '5min';"

# =========================
# pg_hba.conf: CIDR + SCRAM
# =========================
PG_HBA="/etc/postgresql/${PG_VER}/main/pg_hba.conf"
cp "$PG_HBA" "${PG_HBA}.backup.$(date +%F_%H%M%S)"

# Aynı host all all satırlarını şişirmeyelim (basit temizlik)
grep -vE "^\s*host\s+all\s+all\s+.*\s+(md5|scram-sha-256)\s*$" "$PG_HBA" > "${PG_HBA}.tmp" || true
mv "${PG_HBA}.tmp" "$PG_HBA"

echo "host    all     all     ${ALLOW_CIDR}       scram-sha-256" >> "$PG_HBA"

# =========================
# Firewall
# =========================
if command -v ufw >/dev/null 2>&1; then
  ufw allow 5432/tcp
fi

# =========================
# USER + DB
# =========================
psql_as_postgres "DO \$\$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname='${APP_USER}') THEN
    CREATE ROLE ${APP_USER} LOGIN PASSWORD '${APP_PASS}';
  ELSE
    ALTER ROLE ${APP_USER} WITH PASSWORD '${APP_PASS}';
  END IF;
END
\$\$;"

psql_as_postgres "DO \$\$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_database WHERE datname='${APP_DB}') THEN
    CREATE DATABASE ${APP_DB} OWNER ${APP_USER};
  END IF;
END
\$\$;"

# Restart
systemctl restart postgresql

echo ""
echo "🎉 PostgreSQL ${PG_VER} başarıyla kuruldu ve 4GB profil uygulandı!"
echo "======================================================="
echo "🔐 Bağlantı bilgileri:"
echo "Host: <SUNUCU_IP>"
echo "Port: 5432"
echo "Database: ${APP_DB}"
echo "User: ${APP_USER}"
echo "Password: ${APP_PASS}"
echo "CIDR Allow: ${ALLOW_CIDR}"
echo "Auth: scram-sha-256"
echo "======================================================="
echo "✔ Kullanıma hazır!"
