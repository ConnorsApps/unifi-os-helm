# Changelog

Chart releases, newest first; each names the UniFi OS Server release it
packages (the chart's `appVersion`, and the image tag). `make upgrade` and
`make upgrade-verify` write the upstream-upgrade entries.

## 0.12.3

UniFi OS 6.0.24 → 6.0.27 (released 2026-12-29).

- Upstream snapshots: only packages.txt changed.
- Package changes: base-files-deps-common: 6.0.111~1864+g4220b4c0 → 6.0.113~1867+g1618b6af; dbus-bin: 1.16.2-2 → 1.16.6-0+deb13u1; dbus-daemon: 1.16.2-2 → 1.16.6-0+deb13u1; dbus-session-bus-common: 1.16.2-2 → 1.16.6-0+deb13u1; dbus-system-bus-common: 1.16.2-2 → 1.16.6-0+deb13u1; dbus: 1.16.2-2 → 1.16.6-0+deb13u1; libc-bin: 2.41-12+deb13u5 → 2.41-12+deb13u6; libc-l10n: 2.41-12+deb13u5 → 2.41-12+deb13u6; and 16 more.
- Verified: yes (build, test, schema-check; built for linux/amd64); runtime boot not verified.

## 0.12.2

UniFi OS 6.0.24 (released 2026-12-09), unchanged from 0.12.1, with the same image.

- Restarts no longer wait out the whole grace period (120s since 0.12.0, 30s before): the `journalctl` sidecar ignored the stop signal. The restart that installs this version still waits.
- `kubectl logs -c journalctl` shows lines as they are written; they were held back until 4 KB had built up.

## 0.12.1

UniFi OS 6.0.24 (released 2026-12-09), unchanged from 0.12.0, with the same image.

- UniFi Network really connects to RabbitMQ. 0.12.0 set its credentials, but Network takes the broker's address from a different setting and kept trying `localhost`.

## 0.12.0

UniFi OS 6.0.24 (released 2026-12-09), unchanged from 0.11.2; the image is rebuilt. Upgrade before restoring a console backup.

- **Restoring a console backup no longer destroys the users database.** The restore dropped the `ulp-go` role and databases, then failed to log in, leaving them empty and `ulp-go` stopped. Bundled PostgreSQL only; with external PostgreSQL console backup and restore still don't work.
- **The pod shuts down cleanly.** systemd ignored Kubernetes' stop signal, so every restart killed MongoDB and the other services after 30s. The image sets `STOPSIGNAL SIGRTMIN+3`, and `unifi.terminationGracePeriodSeconds` defaults to 120.
- UniFi Network gets its RabbitMQ credentials (the address needs 0.12.1). It never read the connection it was given and retried `127.0.0.1` every 2 minutes, so traffic flows didn't work. Passwords with special characters work too.
- A renewed TLS secret is served within about an hour, without a restart.
- Changing the chart's config or managed passwords now restarts the pod.
- The `discovery-shim` sidecar is gone: UniFi OS 6.0 ships a working `uos-discovery-client`. `unifi.discoveryShim` is accepted and ignored.
- New installs get their own console UUID; every install shared one. Existing installs keep theirs.
- `unifi-identity-update` starts after the app restore, so it no longer runs the previous version; fewer failed units at boot.
- Images are also tagged `<version>-<commit>`, which never moves, for pinning and rollbacks. A chart is released only after its image.
- The install notes warn when `backup` writes to a path that is deleted with its pod.

## 0.11.2

UniFi OS 6.0.24 (released 2026-12-09), unchanged from 0.11.1; the image is rebuilt under the same tag.

- Console backups (**Back Up Now**, **Download**) work with the bundled PostgreSQL: `pg_dump` and `pg_restore` now get a password. With external PostgreSQL the users part of the backup still fails, because the pod has no superuser password (#11).
- `unifi.tls.backendTLSPolicy` applies only to the `https` port, so device inform on 8080 works through the gateway instead of returning 503 (#12).

## 0.11.1

UniFi OS 6.0.24 (released 2026-12-09), unchanged from 0.11.0.

- UniFi Network 11 (installed from the UI) keeps its data in PostgreSQL. The chart provisions an `unifi-network` role and database and points Network at them. Before this, Network 11 hung in `unifi-init` waiting for the in-image PostgreSQL on port 5434. With `useExistingSecrets: true`, create `pg-login-unifi-network`; for external PostgreSQL, create the role (DATABASE.md).

## 0.11.0

UniFi OS 5.1.42 → 6.0.24 (released 2026-12-09).

- Upstream snapshots: changed: units.txt, unit-files.txt, unit-links.txt, config-files.txt, usr-lib.txt, binaries.txt, packages.txt.
- Package changes: adduser: 3.118+deb11u1 → 3.152; apt: 2.2.4 → 3.0.4; base-files-deps-common: added (6.0.111~1864+g4220b4c0); base-files: 11.1+deb11u11 → 13.8+deb13u8; base-passwd: 3.5.51 → 3.6.7; bash: 5.1-2+deb11u1 → 5.2.37-2+b10; bind9-dnsutils: 1:9.16.50-1~deb11u6 → 1:9.20.30-1~deb13u1; bind9-host: 1:9.16.50-1~deb11u6 → 1:9.20.30-1~deb13u1; and 367 more.
- Verified: yes (build, test, schema-check; built for linux/amd64); runtime boot not verified.

## 0.10.2

UniFi OS 5.1.42 (released 2026-09-10), unchanged from 0.10.1.

- JSON schema for the chart values (`values.schema.json`; `make schema` generates it, `make schema-check` fails when it is stale).
- `values.yaml`, `values.env.example.yaml` and the README example start with a `# yaml-language-server: $schema=` comment, so editors validate values.
