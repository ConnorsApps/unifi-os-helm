#!/usr/bin/env bash
# unifi-os container: hand runtime settings to systemd-managed services, then
# run systemd as PID 1 (the bundled UniFi units start as upstream intends).
set -e
# libpq defaults for every unit.
mkdir -p /etc/systemd/system.conf.d
cat > /etc/systemd/system.conf.d/10-postgres-env.conf <<CONF
[Manager]
DefaultEnvironment=PGHOST=${PGHOST} PGPORT=${PGPORT}
CONF
# ulp-go 6.0+ only trusts db.* from a root-owned overrides file.
if [ -f /data/ulp-go/ws/config.props ]; then
  install -d -m 0755 /etc/ulp-go
  install -m 0640 -o root -g ulp-go /data/ulp-go/ws/config.props /etc/ulp-go/config.props
fi
mkdir -p /var/log/nginx /var/lib/unifi
cat > /var/lib/unifi/env-overrides <<CONF
UNIFI_MQ_ENABLED=true
RABBITMQ_URI=${RABBITMQ_URI}
CONF
exec /sbin/init
