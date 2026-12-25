# UniFi OS services

The systemd units inside the `unifi-os` container, and how this chart runs them.
PostgreSQL and RabbitMQ are external (subcharts or your own); MongoDB is embedded.

| Unit | What it is | Depends on | In this chart |
|---|---|---|---|
| `unifi-core` | Node.js platform API; coordinates and proxies the other services | PostgreSQL, `nginx`, `ulp-go`; talks to `uid-agent` (6080), `unifi` (8080/8081), `uos-agent` (11010/11011), discovery (11002) | Runs |
| `unifi` | Java Network application: devices, adoption | `unifi-core`, `unifi-mongodb` (Network 10) or PostgreSQL (Network 11+), RabbitMQ (`RABBITMQ_URI`) | Runs; data on the `unifi` volume (`/var/lib/unifi`; patch.sh keeps it there, 6.0 defaults to `/data/unifi/data`). Network 11+ (installed from the UI) moves its data from MongoDB into the `unifi-network` database on first start; `init.sh` writes its `UNIFI_POSTGRESQL_*` settings, `start.sh` adds them to `env-overrides`, and a `unifi-init` drop-in skips the wait for the local `14-apps` cluster |
| `ulp-go` | Users/identity platform (ULP); owns `/run/ulp-go/jsonrpc.sock` used by the identity services | PostgreSQL; talks to `unifi-core` (11081), `ucs-agent` (9680), `unifi-directory` (13080) | Runs; needs PostgreSQL ≤ 14 (see DATABASE.md). Since 6.0 it takes `db.*` only from root-owned `/etc/ulp-go/config.props`, which `start.sh` copies from `/data/ulp-go/ws/config.props` |
| `unifi-credential-server` | Credential/SSO backend | PostgreSQL, `ulp-go` socket; wants `unifi-directory` | Not installed in the image; the chart still provisions its database |
| `unifi-directory` | Directory (identity/org structure) | PostgreSQL, `ulp-go` socket | Runs |
| `ucs-agent` | Credential-server agent and proxy | PostgreSQL, `ulp-go` socket | Runs |
| `uid-agent` | UID identity and guest portal | PostgreSQL, `ulp-go` socket; after `unifi-core` | Disabled before 6.0, removed in 6.0; the chart still provisions its database |
| `unifi-identity-update` | Identity package updates | PostgreSQL; wants `ulp-go` | Runs |
| `nginx` | Reverse proxy and TLS on 443 | `unifi-core` writes its upstream/site config | Runs; certificate per TLS.md |
| `unifi-mongodb` | Network application database (mongod on 27117) | — | Runs embedded; data in `/var/lib/unifi/db`, logs in `/data/unifi/logs`; its watchdog needs the `mongo` shell |
| `mongodb` | Generic Debian MongoDB unit | — | Masked upstream since 6.0; the `mongodb` volume at `/var/lib/mongodb` is unused but kept (volume claim templates are immutable) |
| `uos-agent` | Host agent (hardware/platform) | — | Stub binary upstream: `Restart=no` drop-in; `unifi-core` logs "No connection to UOS Server Manager" (harmless) |
| `uos-discovery-client` | Discovery helper; HTTP on 11002 for `unifi-core` | — | Stub binary upstream, disabled; the `discovery-shim` sidecar serves 11002 instead |
| `postgresql`, `postgresql@14-main` | Embedded database | — | Stubbed; external. `psql`/`createdb`/`pg_dump`/… wrappers target `PGHOST` |
| `postgresql-cluster@14-apps` | Second embedded cluster (`apps`, port 5434) for console add-on apps | — | Stubbed; Network 11+ expects it, and the chart points Network at external PostgreSQL instead |
| `rabbitmq-server`, `epmd` | Embedded message queue | — | Stubbed; external. Upstream's `high-tier-tuning` drop-in (queue length policies via `rabbitmqctl`) is shadowed, so those policies aren't set on the external broker |
| `fluent-bit-audit`, `audit-shipper.socket`, `unifi-audit-protect`, `unifi-audit-cleanup.timer` | Audit log shipping into `unifi-core`, `/data/audit` retention | `unifi-core` | Runs (new in 6.0) |
| `ubnt-dpkg-*` | Package cache and restore | `/boot/.fwupdate` | App versions installed from the UI are cached in `/persistent/dpkg/<codename>` and reinstalled by `ubnt-dpkg-restore` at every boot |
