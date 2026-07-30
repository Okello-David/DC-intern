# Automatic Runtime Host Configuration

How the deployment keeps working after the EC2 instance is stopped and started,
without anyone editing a configuration file.

---

## 1. The problem this solves

Both of these appeared in the browser while the page itself still loaded:

```
Could not load existing profiles: Request failed with status 400
Could not save profile: Request failed with status 400
```

The same failure has now been produced by **two different triggers**, which is
the argument for automating it rather than fixing it by hand again:

1. **2026-07-24** — the instance was stopped and started, came back with a new
   public IPv4, and `ALLOWED_HOSTS` still held the old one.
2. **2026-07-30** — an Elastic IP had since been attached, so the address was
   stable, but a manual edit of `/etc/dc-intern/backend.env` left the literal
   placeholder text `YOUR_NEW_PUBLIC_IP` in `ALLOWED_HOSTS`. `CORS_ALLOWED_ORIGINS`
   and `CSRF_TRUSTED_ORIGINS` in the same file had been filled in correctly — only
   that one line was missed.

Different causes, identical symptom, and the second one shows the real risk is
not the changing address so much as **a human editing that line at all**.

### Root cause: `DisallowedHost`, nothing else

Nginx passes the browser's `Host` header straight through to Django:

```nginx
proxy_set_header Host $host;        # deploy/nginx/dc-intern.conf.template
```

So the moment the address changes, Django receives a `Host` it does not
recognise, raises `DisallowedHost`, and — because that is a
`SuspiciousOperation` — returns a plain **400 Bad Request**.

The other candidates were ruled out rather than assumed:

| Candidate | Ruled out because |
|---|---|
| **`DisallowedHost`** | ✅ **This is it.** A `SuspiciousOperation` becomes a 400 for *every* method, which is why a GET and a POST failed identically and at the same moment. |
| CSRF rejection | Would be **403**, not 400. And these endpoints are anonymous — DRF's `SessionAuthentication` only enforces CSRF for an authenticated session. |
| Serializer validation | Would be **POST-only**, never a GET, and returns a JSON field-error body. `frontend/src/services/api.js` renders those as `full_name: …`, not as the generic message the user saw. |
| Malformed frontend request | The bundle calls the relative `/api`; there is no address in it to be wrong. |
| Nginx proxy headers | Already correct — `Host`, `X-Real-IP`, `X-Forwarded-For`, `X-Forwarded-Proto` are all set, once each. |
| Stale frontend build | Ruled out by the same relative-URL design, and `deploy_frontend.sh` already fails the build if `127.0.0.1:8000` appears in `dist/`. |

Confirmed on the live instance with two curls to the *same* URL — the fastest
triage there is, because the only difference is the `Host` header:

```bash
curl -s -o /dev/null -w '%{http_code}\n' http://16.192.137.239/api/health/                  # 400
curl -s -o /dev/null -w '%{http_code}\n' -H 'Host: 127.0.0.1' http://16.192.137.239/api/health/  # 200
```

A `400` from the first and a `200` from the second means the request never got
past host validation — the application and the database are fine. Static files
keep serving throughout, because Nginx never consults `ALLOWED_HOSTS`.

Reproduced locally too, against a real server, using the environment file the
sync script generates:

| `Host` header | `GET /api/profiles/` | `POST /api/profiles/` (valid) |
|---|---|---|
| `203.0.113.10` — current address | `200` | `201` |
| `198.51.100.25` — previous address | `400` | `400` |

The 400 body is Django's own `<h1>Bad Request (400)</h1>` HTML page, which the
frontend's error reader cannot parse into a field message — hence the generic
"Request failed with status 400" the student sees.

**Contributing factor.** `settings.py` used to fall back to
`ALLOWED_HOSTS=127.0.0.1,localhost` whenever the variable was missing. A server
in that state starts cleanly, passes every check run *from the instance*, and
returns 400 to every real visitor. That silent failure mode is now an error at
startup.

---

## 2. Architecture

```
 EC2 boot
    │
    ├── network-online.target
    │
    ├── dc-intern-runtime-host.service        ← NEW  (oneshot, root, RemainAfterExit)
    │      │
    │      ├── PUT  /latest/api/token                   IMDSv2 token (no IMDSv1, ever)
    │      ├── GET  /latest/meta-data/public-ipv4       retried, validated
    │      ├── GET  /latest/meta-data/public-hostname   best effort
    │      ├── GET  /latest/meta-data/local-ipv4        best effort
    │      │
    │      └── atomic write /etc/dc-intern/runtime-host.env   (root:ec2-user 0640)
    │               ALLOWED_HOSTS=<public-ip>,<public-dns>,<private-ip>,127.0.0.1,localhost
    │               CSRF_TRUSTED_ORIGINS=http://<public-ip>,http://<public-dns>
    │
    └── dc-intern-backend.service             Requires= + After= the unit above
           EnvironmentFile=/etc/dc-intern/backend.env          secrets, hand-managed
           EnvironmentFile=-/etc/dc-intern/runtime-host.env    hosts, auto-managed → wins
                    │
                    └── Gunicorn → Django, with the correct ALLOWED_HOSTS
```

### Three decisions worth stating

**A separate file, not an edit to `backend.env`.** The automation never opens,
parses, or rewrites the file that holds `SECRET_KEY` and `DB_PASSWORD`. It
cannot corrupt what it cannot read. systemd applies `EnvironmentFile`
directives in order and a later file overrides an earlier one, so the two
generated values win without anything else being touched.

**`Requires=`, not `Wants=`.** If the address cannot be determined, Gunicorn
does **not** start. Starting it anyway would mean serving 400 to every visitor
while `systemctl status` shows green — the exact failure that took a manual
investigation last time. A unit that refuses to start is visible in
`systemctl --failed`; a service quietly answering 400 is not.

**`Type=oneshot` + `RemainAfterExit=yes`.** The unit stays "active" once it has
run, so the backend's dependency is satisfied for the rest of the boot and a
plain `systemctl restart dc-intern-backend` does not re-run detection. The
address only changes across a stop/start, and that is a new boot.

---

## 3. Files

### Added

| File | Purpose |
|---|---|
| `deploy/scripts/sync_runtime_host.sh` | Detects the current addresses over IMDSv2 and writes the drop-in. Idempotent, atomic, retrying. |
| `deploy/systemd/dc-intern-runtime-host.service` | Runs the script at boot, before the backend. |
| `deploy/scripts/verify_deployment.sh` | One command that proves the whole deployment works, including after a restart. |
| `deploy/systemd/dc-intern-backend.service.d/10-runtime-host.conf` | Drop-in that adds the dependency and the second `EnvironmentFile` to whichever backend unit an instance happens to be running. This is what is deployed live. |
| `deploy/host-sync.conf.example` | Optional overrides (a domain name, the TLS scheme). Not needed for the default setup. |
| `backend/config/hosts.py` | Parses and validates `ALLOWED_HOSTS` / `CSRF_TRUSTED_ORIGINS`. Unit-tested, no wildcards, fails loudly in production. |
| `docs/RUNTIME_HOST_SYNC.md` | This file. |

### Changed

| File | Change |
|---|---|
| `deploy/systemd/dc-intern-backend.service` | `Requires=` / `After=` the new unit; second `EnvironmentFile=-` for the drop-in. |
| `backend/config/settings.py` | `ALLOWED_HOSTS` and `CSRF_TRUSTED_ORIGINS` now go through `config/hosts.py`. Same environment variables as before. |
| `deploy/scripts/deploy_backend.sh` | Installs and runs the sync unit before the Django checks; sources the drop-in in `manage()`; `ALLOWED_HOSTS` is no longer a required key in `backend.env`. |
| `deploy/backend.env.example` | `ALLOWED_HOSTS` / `CSRF_TRUSTED_ORIGINS` removed, with an explanation of where they now come from. |
| `backend/career/tests.py` | 29 new tests (see §8). |

Deliberately **unchanged**: the Nginx template (its proxy headers were already
correct), the React frontend (already builds against the relative `/api`), and
every application feature.

---

## 4. Installing it on EC2

Through Session Manager, as `ec2-user`:

```bash
cd /opt/dc-intern
git fetch origin
git checkout fix/runtime-host-configuration
git pull

# The deploy script installs both units, runs the sync, and restarts the backend.
SERVER_NAME=_ ./deploy/scripts/deploy_backend.sh
```

### Surgical install — what was actually done on the live instance

The unit installed on the instance is an older hand-written one (`Type=simple`,
`Restart=always`), not the version in this repository, and the instance's git
checkout has drifted. Replacing the unit or running `git pull` there would
change more than the problem requires. The deployed change is therefore a
**drop-in**, which adds the two needed directives and touches nothing else:

```bash
cd /opt/dc-intern

# 1. The script and the sync unit.
sudo install -o ec2-user -g ec2-user -m 755 \
     deploy/scripts/sync_runtime_host.sh /opt/dc-intern/deploy/scripts/
sudo install -o ec2-user -g ec2-user -m 755 \
     deploy/scripts/verify_deployment.sh /opt/dc-intern/deploy/scripts/
sudo install -o root -g root -m 644 \
     deploy/systemd/dc-intern-runtime-host.service /etc/systemd/system/

# 2. The drop-in, instead of replacing the backend unit.
sudo install -d -m 755 /etc/systemd/system/dc-intern-backend.service.d
sudo install -o root -g root -m 644 \
     deploy/systemd/dc-intern-backend.service.d/10-runtime-host.conf \
     /etc/systemd/system/dc-intern-backend.service.d/

# 3. Dry run first — prints public addresses only, changes nothing.
sudo systemctl daemon-reload
./deploy/scripts/sync_runtime_host.sh --check

# 4. Go.
sudo systemctl enable --now dc-intern-runtime-host
sudo systemctl restart dc-intern-backend
./deploy/scripts/verify_deployment.sh
```

Back up the existing unit first if you do replace it wholesale:
`sudo cp -a /etc/systemd/system/dc-intern-backend.service /root/dc-intern-backend.service.bak.$(date +%Y%m%d%H%M%S)`.

### One-time cleanup of `backend.env`

Not required — the drop-in overrides them either way — but worth doing so the
next person reading the file is not misled by a value that no longer applies:

```bash
sudo nano /etc/dc-intern/backend.env
#   comment out ALLOWED_HOSTS=...
#   comment out CSRF_TRUSTED_ORIGINS=...
sudo systemctl restart dc-intern-backend
```

---

## 5. Testing it manually

```bash
# Dry run: show what would be written, change nothing. Safe at any time.
/opt/dc-intern/deploy/scripts/sync_runtime_host.sh --check

# Just the detected address.
/opt/dc-intern/deploy/scripts/sync_runtime_host.sh --print-public-ip

# Run it for real (idempotent — a second run reports "unchanged").
sudo systemctl restart dc-intern-runtime-host

# What it produced. Public addresses only; this file holds no secret.
sudo cat /etc/dc-intern/runtime-host.env

# Full deployment verification, including a real POST and its cleanup.
/opt/dc-intern/deploy/scripts/verify_deployment.sh
```

**The real test** is a stop/start from the console. Reconnect afterwards and run
`verify_deployment.sh` — it must pass with no manual edit.

---

## 6. Inspecting logs

```bash
# Did the sync run this boot, and what did it decide?
sudo journalctl -u dc-intern-runtime-host -b

# Ordering: the sync must appear before Gunicorn starts.
sudo journalctl -b -u dc-intern-runtime-host -u dc-intern-backend

# The backend itself.
sudo journalctl -u dc-intern-backend -n 50

# Rejected hosts show up as DisallowedHost in the access/error path.
sudo journalctl -u dc-intern-backend | grep -i disallowedhost
sudo tail -50 /var/log/nginx/dc-intern.access.log
```

Everything the sync unit logs is a public address, so the journal is safe to
read over a screen share.

---

## 7. Rolling it back

The change is additive; rollback is disabling one unit.

```bash
# 1. Stop the automation.
sudo systemctl disable --now dc-intern-runtime-host

# 2. Remove the drop-in that adds Requires= and the second EnvironmentFile.
#    (This is all that was added to the live instance; the unit file itself was
#    never modified, so there is nothing to restore.)
sudo rm -f /etc/systemd/system/dc-intern-backend.service.d/10-runtime-host.conf
sudo rmdir --ignore-fail-on-non-empty /etc/systemd/system/dc-intern-backend.service.d
sudo systemctl daemon-reload

#    If the unit file itself was replaced, the pre-change copy is at
#    /root/dc-intern-backend.service.bak.<timestamp>.

# 3. Put the values back by hand, as before.
sudo nano /etc/dc-intern/backend.env
#   ALLOWED_HOSTS=<current-public-ip>,127.0.0.1,localhost
#   CSRF_TRUSTED_ORIGINS=http://<current-public-ip>
sudo systemctl restart dc-intern-backend

# 4. Optional: remove the generated file.
sudo rm -f /etc/dc-intern/runtime-host.env
```

To keep the automation but stop it blocking startup, change `Requires=` to
`Wants=` in `dc-intern-backend.service` and `daemon-reload`. The backend will
then start with whatever hosts it already has if detection fails.

---

## 8. Automated tests

`backend/career/tests.py`, run with `python manage.py test career`. 93 tests,
of which 29 are new. No AWS call, no network, no metadata service.

| Class | Covers |
|---|---|
| `AllowedHostsParsingTests` | Comma-separated parsing, whitespace and blank entries, de-duplication, `localhost` + IPv4 together, the exact string the sync script generates, IPv6 literals; wildcard, scheme, path and port all refused; empty in production raises, empty in development falls back to localhost. |
| `CsrfTrustedOriginsParsingTests` | Scheme preserved, trailing slash normalised, duplicates removed, empty allowed; missing scheme, wildcard and path refused. |
| `HostHeaderEnforcementTests` | `GET /api/profiles/` → 200 and `POST /api/profiles/` → 201 for an allowed host; both → 400 for the previous public IP and for an arbitrary host; invalid data on a trusted host still → 400 with a field-error body; `127.0.0.1`/`localhost` still work for on-instance smoke tests; no wildcard in the live settings. |
| `ProxiedHostHeaderTests` | `X-Forwarded-Host` (what Nginx sends, and what `USE_X_FORWARDED_HOST` makes Django trust) is subject to the same list. |

---

## 9. Security notes

- **IMDSv2 only.** A token is obtained with a `PUT` and sent on every `GET`.
  There is no IMDSv1 fallback: the PUT step is what makes the metadata service
  resistant to SSRF, and a fallback would quietly give that up.
- **No wildcard.** `ALLOWED_HOSTS=['*']` is refused in two independent places —
  the shell script will not write one, and `config/hosts.py` will not accept
  one.
- **No secrets touched, printed, or committed.** The sync script never opens
  `backend.env`. `verify_deployment.sh` reads the running process environment
  only through `grep -q`, so a match is reported without any value being shown.
- **No AWS credentials on the instance.** The metadata service needs none, and
  the instance role remains the only identity in use.
- **Unchanged security posture.** `DEBUG=False`, `USE_HTTPS=False`, no HSTS, no
  secure cookies, no HTTPS redirect — all exactly as before, because there is
  still no TLS. The generated origins use `http://` for the same reason.
- The drop-in is written `root:ec2-user 0640`, matching `backend.env`, even
  though it contains nothing sensitive.

**One sandboxing note, learned the hard way.** The sync unit sets
`ProtectSystem=full`, which mounts `/usr`, `/boot` **and `/etc`** read-only —
`full` adds `/etc` on top of the default `yes`. The first deployment attempt
failed with `mktemp: ... Read-only file system` for exactly that reason. It
needs the explicit exception:

```ini
ProtectSystem=full
ReadWritePaths=-/etc/dc-intern
```

The leading `-` means "ignore if absent", so an instance without that directory
still starts the unit and gets the script's own clear error rather than an
obscure mount-namespace failure from systemd.

---

## 10. Remaining limitations

- **An Elastic IP is already attached** (`16.192.137.239`, allocated
  2026-07-24), so the public address no longer changes on stop/start. That
  removes the *original* trigger, and the sync unit simply detects the same
  address every boot. It still earns its place: the 2026-07-30 outage was a
  hand-edited placeholder, not a changed address, and the sync makes that line
  something no human needs to touch. **A domain name plus TLS is the remaining
  step** — the address is stable now, but it is still a bare IP over HTTP.
- **HTTP only.** Add TLS, then set `USE_HTTPS=True` in `backend.env` and
  `RUNTIME_HOST_SCHEME=https` in `/etc/dc-intern/host-sync.conf` together.
- **Depends on the instance metadata service.** If IMDS is disabled on the
  instance, the unit fails and — by design — the backend does not start.
  `ALLOW_MISSING_PUBLIC_IP=1` is the documented escape hatch.
- **The drop-in is machine-owned.** Hand edits to
  `/etc/dc-intern/runtime-host.env` are lost at the next boot. Persistent
  additions belong in `/etc/dc-intern/host-sync.conf`.
- **Nothing detects an address change while the instance keeps running.** That
  cannot happen with a stop/start (which is a reboot), but re-attaching an ENI
  live would need a manual `systemctl restart dc-intern-runtime-host`.
