#!/bin/bash

echo "🚀 PostgreSQL 16 Kurulumu Başlıyor..."

# Sistem güncelle
apt update && apt upgrade -y

# PostgreSQL kurulum
apt install postgresql postgresql-contrib -y

echo "🔧 PostgreSQL optimize ediliyor..."

PG_CONF="/etc/postgresql/16/main/postgresql.conf"
PG_HBA="/etc/postgresql/16/main/pg_hba.conf"

# Config yedek
cp $PG_CONF $PG_CONF.backup
cp $PG_HBA $PG_HBA.backup

# Performans ayarları
cat <<EOF >> $PG_CONF

# ===========================
# 1 GB RAM OPTIMIZED SETTINGS
# ===========================

shared_buffers = 256MB
effective_cache_size = 512MB
work_mem = 8MB
maintenance_work_mem = 64MB
wal_buffers = 4MB
max_connections = 30
max_worker_processes = 2
max_parallel_workers = 2
max_parallel_workers_per_gather = 1
random_page_cost = 1.1
effective_io_concurrency = 100

# Autovacuum
autovacuum = on
autovacuum_naptime = '5min'

# Remote access
listen_addresses = '*'
EOF

# Uzak bağlantı izni
echo "host    all     all     0.0.0.0/0       md5" >> $PG_HBA

# Firewall port aç
ufw allow 5432/tcp

# PostgreSQL kullanıcı ve DB oluşturma
APP_USER="appuser"
APP_PASS="D4!f7QpZk9sA"
APP_DB="appdb"

sudo -u postgres psql <<EOF
CREATE USER $APP_USER WITH PASSWORD '$APP_PASS';
CREATE DATABASE $APP_DB OWNER $APP_USER;
GRANT ALL PRIVILEGES ON DATABASE $APP_DB TO $APP_USER;
EOF

# Restart
systemctl restart postgresql

echo ""
echo "🎉 PostgreSQL 16 başarıyla kuruldu ve optimize edildi!"
echo "======================================================="
echo "🔐 Bağlantı bilgileri:"
echo "User: $APP_USER"
echo "Password: $APP_PASS"
echo "Database: $APP_DB"
echo "Port: 5432"
echo "======================================================="
echo "✔ Kullanıma hazır!"
