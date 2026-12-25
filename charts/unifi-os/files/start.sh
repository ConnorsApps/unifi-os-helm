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
# unifi.service env; Network 11+'s PostgreSQL connection comes from init.sh.
o=/var/lib/unifi/env-overrides
install -m 0640 -o root -g unifi /dev/null "$o"
cat >> "$o" <<CONF
UNIFI_MQ_ENABLED=true
CONF
cat /data/unifi-network/postgres.env >> "$o" 2>/dev/null || true
# Network's RabbitMQ connection: the credentials come only from rmq.* in system.properties,
# the address only from Spring's settings (rmq.host is overridden by Spring's localhost).
if [ -n "${RABBITMQ_URI:-}" ]; then
  if [[ $RABBITMQ_URI =~ ^amqps?://([^:@/]*):?([^@/]*)@([^:/?]+):?([0-9]*) ]]; then
    dec() { printf '%b' "${1//%/\\x}"; }
    RABBITMQ_USERNAME="$(dec "${BASH_REMATCH[1]}")" RABBITMQ_PASSWORD="$(dec "${BASH_REMATCH[2]}")"
    RABBITMQ_HOST="${BASH_REMATCH[3]}" RABBITMQ_PORT="${BASH_REMATCH[4]:-5672}"
  else
    echo "rabbitmq.connection.uri is not amqp://user:password@host:port; Network won't use RabbitMQ" >&2
  fi
fi
if [ -n "${RABBITMQ_HOST:-}" ]; then
  props=/var/lib/unifi/system.properties
  [ -f "$props" ] || install -m 0640 -o unifi -g unifi /dev/null "$props"
  rest="$(grep -v '^rmq\.\(host\|port\|username\|password\)=' "$props" || true)"
  { [ -z "$rest" ] || printf '%s\n' "$rest"
    printf 'rmq.%s=%s\n' host "$RABBITMQ_HOST" port "${RABBITMQ_PORT:-5672}" \
      username "${RABBITMQ_USERNAME//\\/\\\\}" password "${RABBITMQ_PASSWORD//\\/\\\\}"
  } > "$props"
  printf 'SPRING_RABBITMQ_HOST=%s\nSPRING_RABBITMQ_PORT=%s\n' "$RABBITMQ_HOST" "${RABBITMQ_PORT:-5672}" >> "$o"
fi
exec /sbin/init
