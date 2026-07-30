#!/usr/bin/env bash
#
# Keep Django's ALLOWED_HOSTS and CSRF_TRUSTED_ORIGINS in step with the EC2
# instance's CURRENT public IPv4 address.
#
# Why this exists
# ---------------
# The instance has no Elastic IP, so every stop/start gives it a new public
# IPv4. Nginx forwards the browser's Host header to Django unchanged
# (proxy_set_header Host $host), so as soon as the address changes, every
# request arrives with a Host that is not in ALLOWED_HOSTS. Django raises
# DisallowedHost, which is a SuspiciousOperation, which becomes a plain
# 400 Bad Request — for GET as well as POST. That is the "Could not load
# existing profiles: Request failed with status 400" the frontend shows.
#
# It used to be fixed by hand-editing /etc/dc-intern/backend.env after every
# restart. This script removes that step: it reads the current addresses from
# the instance metadata service at boot and writes them to a small drop-in
# environment file that systemd loads AFTER backend.env, so the drop-in wins.
#
# What it deliberately does NOT do
# --------------------------------
# It never opens, parses, or rewrites /etc/dc-intern/backend.env. SECRET_KEY,
# DB_PASSWORD and every other secret live in that file and are none of this
# script's business — which is also why nothing it prints can ever be a secret:
# the only values it handles are a public IP, a public DNS name and a private
# IP, all already visible to anyone who can reach the site.
#
# Usage
# -----
#   sudo /opt/dc-intern/deploy/scripts/sync_runtime_host.sh          # write
#        /opt/dc-intern/deploy/scripts/sync_runtime_host.sh --check  # dry run
#        /opt/dc-intern/deploy/scripts/sync_runtime_host.sh --print-public-ip
#
# It normally runs unattended, as root, from dc-intern-runtime-host.service,
# ordered before dc-intern-backend.service. Safe to run by hand at any time:
# it is idempotent, and a run that changes nothing says so and leaves the file
# untouched.
#
# Full documentation: docs/RUNTIME_HOST_SYNC.md

set -Eeuo pipefail
IFS=$'\n\t'

# Never add `set -x`. This script is careful not to touch secrets, but a trace
# left enabled here would end up in the systemd journal on every boot.

# --------------------------------------------------------------------------
# Configuration — every value overridable, so the script can be exercised
# against a scratch file before it is pointed at a real instance.
# --------------------------------------------------------------------------

# The drop-in systemd loads after backend.env. Machine-owned: it is rewritten
# from metadata on every boot, so hand edits here do not survive a restart.
OUTPUT_FILE="${RUNTIME_HOST_FILE:-/etc/dc-intern/runtime-host.env}"

# Optional operator overrides, sourced if present. The place to put a domain
# name that must keep working across reboots:
#   EXTRA_ALLOWED_HOSTS=careers.example.com
#   EXTRA_CSRF_TRUSTED_ORIGINS=https://careers.example.com
CONFIG_FILE="${RUNTIME_HOST_CONFIG:-/etc/dc-intern/host-sync.conf}"

# Link-local metadata address. Reachable only from the instance itself.
IMDS_BASE="${IMDS_BASE:-http://169.254.169.254}"
IMDS_TOKEN_TTL="${IMDS_TOKEN_TTL:-300}"
IMDS_TIMEOUT="${IMDS_TIMEOUT:-5}"

# At boot this can run before the ENI is fully up, so a first failure is
# expected rather than exceptional. 10 attempts x 3s bounds the wait at ~30s,
# comfortably inside systemd's default 90s start timeout.
IMDS_ATTEMPTS="${IMDS_ATTEMPTS:-10}"
IMDS_RETRY_DELAY="${IMDS_RETRY_DELAY:-3}"

# http while the MVP is HTTP-only (USE_HTTPS=False). Set to https on the day a
# certificate exists — at the same time as USE_HTTPS=True in backend.env.
# The empty-string copy records whether the caller set it, so the config file
# can supply a persistent value without overriding an explicit one.
RUNTIME_HOST_SCHEME_FROM_ENV="${RUNTIME_HOST_SCHEME:-}"
RUNTIME_HOST_SCHEME="${RUNTIME_HOST_SCHEME:-http}"

# Escape hatch for an instance that legitimately has no public IPv4 (moved
# behind a load balancer, or reachable only through a private address). Off by
# default: on this deployment, no public IP means the site is unreachable, and
# failing loudly is better than starting Django with last boot's address.
ALLOW_MISSING_PUBLIC_IP="${ALLOW_MISSING_PUBLIC_IP:-0}"

# Ownership of the generated file: readable by the service account, writable
# only by root. Same rule as backend.env.
FILE_OWNER="${RUNTIME_HOST_OWNER:-root:ec2-user}"
FILE_MODE="${RUNTIME_HOST_MODE:-640}"

MODE=write

log()  { printf '    %s\n' "$*"; }
warn() { printf 'WARNING: %s\n' "$*" >&2; }
fail() { printf 'ERROR: %s\n' "$*" >&2; exit 1; }

usage() {
    cat <<'USAGE'
sync_runtime_host.sh — write ALLOWED_HOSTS and CSRF_TRUSTED_ORIGINS for the
instance's current public IPv4 into a systemd environment drop-in.

  (no arguments)      Detect and write the drop-in. Must run as root.
  --check, --dry-run  Print what would be written; change nothing.
  --print-public-ip   Print the detected public IPv4 and exit.
  -h, --help          This text.

Environment overrides: RUNTIME_HOST_FILE, RUNTIME_HOST_CONFIG, IMDS_BASE,
IMDS_ATTEMPTS, IMDS_RETRY_DELAY, IMDS_TIMEOUT, RUNTIME_HOST_SCHEME,
ALLOW_MISSING_PUBLIC_IP, RUNTIME_HOST_OWNER, RUNTIME_HOST_MODE.

See docs/RUNTIME_HOST_SYNC.md.
USAGE
}

while (( $# > 0 )); do
    case "$1" in
        --check|--dry-run)   MODE=check ;;
        --print-public-ip)   MODE=print-ip ;;
        -h|--help)           usage; exit 0 ;;
        *)                   fail "Unknown argument: $1 (try --help)" ;;
    esac
    shift
done

# --------------------------------------------------------------------------
# Instance Metadata Service v2 only
# --------------------------------------------------------------------------
# IMDSv2 is session-oriented: a PUT obtains a short-lived token, and every
# subsequent GET must carry it. That single extra step is what defeats the
# SSRF-to-credential-theft path that made IMDSv1 dangerous — a tricked
# server-side HTTP client can usually be made to issue a GET, but not a PUT
# with a custom header. There is deliberately no IMDSv1 fallback here: if the
# instance requires v2 (it should), a fallback would only ever hide a problem.

imds_token() {
    local attempt=1 token

    while (( attempt <= IMDS_ATTEMPTS )); do
        if token=$(curl --silent --fail --max-time "${IMDS_TIMEOUT}" \
                        -X PUT "${IMDS_BASE}/latest/api/token" \
                        -H "X-aws-ec2-metadata-token-ttl-seconds: ${IMDS_TOKEN_TTL}" \
                        2>/dev/null) && [[ -n ${token} ]]; then
            printf '%s' "${token}"
            return 0
        fi

        if (( attempt < IMDS_ATTEMPTS )); then
            sleep "${IMDS_RETRY_DELAY}"
        fi

        attempt=$(( attempt + 1 ))
    done

    return 1
}

# One metadata read. A 404 (the instance has no such attribute — no public IP,
# for example) and a connection failure both come back as "no value"; the
# caller decides whether that is fatal.
imds_get() {
    local path=$1 value

    value=$(curl --silent --fail --max-time "${IMDS_TIMEOUT}" \
                 -H "X-aws-ec2-metadata-token: ${TOKEN}" \
                 "${IMDS_BASE}/latest/meta-data/${path}" 2>/dev/null) || return 1

    printf '%s' "${value}"
}

# Same, but retried — used for the one value the deployment cannot do without.
imds_get_retrying() {
    local path=$1 attempt=1 value

    while (( attempt <= IMDS_ATTEMPTS )); do
        if value=$(imds_get "${path}") && [[ -n ${value} ]]; then
            printf '%s' "${value}"
            return 0
        fi

        if (( attempt < IMDS_ATTEMPTS )); then
            sleep "${IMDS_RETRY_DELAY}"
        fi

        attempt=$(( attempt + 1 ))
    done

    return 1
}

# --------------------------------------------------------------------------
# Validation
# --------------------------------------------------------------------------
# Whatever comes back over the network is treated as untrusted input. A proxy's
# error page or a truncated response must never reach ALLOWED_HOSTS, where it
# would either break startup or, worse, look like a valid host.

IPV4_OCTET='(25[0-5]|2[0-4][0-9]|1[0-9]{2}|[1-9]?[0-9])'

is_ipv4() {
    [[ $1 =~ ^${IPV4_OCTET}\.${IPV4_OCTET}\.${IPV4_OCTET}\.${IPV4_OCTET}$ ]]
}

is_hostname() {
    # A DNS name: dotted, no scheme, no path, no wildcard, sane length.
    [[ $1 =~ ^[A-Za-z0-9][A-Za-z0-9.-]{0,251}[A-Za-z0-9]$ && $1 == *.* ]]
}

# --------------------------------------------------------------------------
# List building
# --------------------------------------------------------------------------

hosts=()
origins=()

# Append if non-empty and not already present. De-duplication happens here, so
# the generated file cannot contain a repeated value however many sources
# suggest the same one.
add_unique() {
    local target_name=$1 value=$2
    local -n target_ref="${target_name}"
    local existing

    [[ -n ${value} ]] || return 0

    for existing in ${target_ref[@]+"${target_ref[@]}"}; do
        if [[ ${existing} == "${value}" ]]; then
            return 0
        fi
    done

    target_ref+=("${value}")
}

# Split a comma-separated operator override into individual entries.
#
# `read -a` rather than an unquoted array assignment on purpose: the latter
# would apply pathname expansion as well as word splitting, so a stray `*` in
# the config file would silently turn into a list of filenames from the current
# directory. `read` splits on IFS and nothing else.
add_csv() {
    local target_name=$1 raw=$2 entry
    local parts=()

    [[ -n ${raw} ]] || return 0

    IFS=',' read -r -a parts <<< "${raw}"

    for entry in ${parts[@]+"${parts[@]}"}; do
        add_unique "${target_name}" "${entry//[[:space:]]/}"
    done
}

join_csv() {
    local -n array_ref="$1"
    local joined='' entry

    for entry in ${array_ref[@]+"${array_ref[@]}"}; do
        joined+="${entry},"
    done

    printf '%s' "${joined%,}"
}

# --------------------------------------------------------------------------
# Gather
# --------------------------------------------------------------------------

# Read one KEY=value out of the optional operator config.
#
# Parsed, not sourced. `source` would execute the file — an unquoted value with
# a space in it becomes a command, and anyone who can write the file gets to run
# code as root at boot. This reads the last assignment for the key, ignores
# comments and everything else, and strips one layer of surrounding quotes.
read_config_value() {
    local key=$1 line value='' candidate

    [[ -r ${CONFIG_FILE} ]] || return 0

    while IFS= read -r line || [[ -n ${line} ]]; do
        [[ ${line} =~ ^[[:space:]]*${key}[[:space:]]*= ]] || continue

        candidate=${line#*=}
        candidate=${candidate%$'\r'}
        candidate=${candidate#"${candidate%%[![:space:]]*}"}
        candidate=${candidate%"${candidate##*[![:space:]]}"}

        if [[ ${candidate} == \"*\" || ${candidate} == \'*\' ]]; then
            candidate=${candidate:1:${#candidate}-2}
        fi

        value=${candidate}
    done < "${CONFIG_FILE}"

    printf '%s' "${value}"
}

# An override already in the environment (a hand-run for testing) wins over the
# config file, which is the usual precedence for this kind of script.
EXTRA_ALLOWED_HOSTS="${EXTRA_ALLOWED_HOSTS:-$(read_config_value EXTRA_ALLOWED_HOSTS)}"
EXTRA_CSRF_TRUSTED_ORIGINS="${EXTRA_CSRF_TRUSTED_ORIGINS:-$(read_config_value EXTRA_CSRF_TRUSTED_ORIGINS)}"

# Both of these are settings an operator wants to survive a reboot, so the
# config file can carry them too. The environment still wins.
if [[ ${ALLOW_MISSING_PUBLIC_IP} != 1 ]] && [[ $(read_config_value ALLOW_MISSING_PUBLIC_IP) == 1 ]]; then
    ALLOW_MISSING_PUBLIC_IP=1
fi

config_scheme=$(read_config_value RUNTIME_HOST_SCHEME)
if [[ -z ${RUNTIME_HOST_SCHEME_FROM_ENV} && -n ${config_scheme} ]]; then
    RUNTIME_HOST_SCHEME=${config_scheme}
fi

case "${RUNTIME_HOST_SCHEME}" in
    http|https) ;;
    *) fail "RUNTIME_HOST_SCHEME must be http or https, not '${RUNTIME_HOST_SCHEME}'." ;;
esac

TOKEN=$(imds_token) || fail "Could not obtain an IMDSv2 token from ${IMDS_BASE} after ${IMDS_ATTEMPTS} attempts.
       If this is not an EC2 instance, that is expected. On EC2, check that the
       instance metadata service is enabled and that HttpTokens is 'required'
       or 'optional' (this script only ever uses v2)."

public_ipv4=$(imds_get_retrying 'public-ipv4' || true)

if [[ -n ${public_ipv4} ]] && ! is_ipv4 "${public_ipv4}"; then
    fail "The metadata service returned something that is not an IPv4 address for public-ipv4. Refusing to write it."
fi

if [[ -z ${public_ipv4} ]]; then
    if [[ ${ALLOW_MISSING_PUBLIC_IP} != 1 ]]; then
        fail "No public IPv4 address is associated with this instance.
       Django would then be configured for a host nobody can reach, so this is
       treated as a failure and the backend is not started with a stale
       address. If the instance is intentionally private (behind a load
       balancer, or reached only through a VPN), set ALLOW_MISSING_PUBLIC_IP=1
       in ${CONFIG_FILE} and add the real hostname to EXTRA_ALLOWED_HOSTS."
    fi
    warn "No public IPv4 found; continuing because ALLOW_MISSING_PUBLIC_IP=1."
fi

# Best effort, both of them: the deployment works without either.
public_hostname=$(imds_get 'public-hostname' || true)
if ! is_hostname "${public_hostname}"; then
    public_hostname=''
fi

private_ipv4=$(imds_get 'local-ipv4' || true)
if ! is_ipv4 "${private_ipv4}"; then
    private_ipv4=''
fi

# --------------------------------------------------------------------------
# Compose
# --------------------------------------------------------------------------
# Order matters only for readability; Django matches on membership.
#
#   public IPv4     what a browser actually sends today
#   public DNS      the ec2-...amazonaws.com name for the same instance, so the
#                   site works whichever of the two is typed
#   private IPv4    lets an in-VPC health check or a future load balancer reach
#                   the app by its private address
#   127.0.0.1 /     the deploy and verification scripts curl the instance from
#   localhost       itself; without these, every local smoke test 400s

add_unique hosts "${public_ipv4}"
add_unique hosts "${public_hostname}"
add_unique hosts "${private_ipv4}"
add_unique hosts '127.0.0.1'
add_unique hosts 'localhost'
add_csv    hosts "${EXTRA_ALLOWED_HOSTS}"

# Origins carry a scheme. Only the publicly reachable names need to be trusted
# for unsafe requests — a browser never sends a loopback origin to this server.
if [[ -n ${public_ipv4} ]]; then
    add_unique origins "${RUNTIME_HOST_SCHEME}://${public_ipv4}"
fi
if [[ -n ${public_hostname} ]]; then
    add_unique origins "${RUNTIME_HOST_SCHEME}://${public_hostname}"
fi
add_csv origins "${EXTRA_CSRF_TRUSTED_ORIGINS}"

allowed_hosts=$(join_csv hosts)
csrf_origins=$(join_csv origins)

# A wildcard can only get here through an operator override, but it would
# disable host validation entirely, so it is refused rather than written.
case "${allowed_hosts}${csrf_origins}" in
    *'*'*) fail "A wildcard entry reached the generated configuration (check EXTRA_ALLOWED_HOSTS / EXTRA_CSRF_TRUSTED_ORIGINS in ${CONFIG_FILE}). Wildcards are not accepted." ;;
esac

# No timestamp in the header, deliberately: the file is then a pure function of
# the instance's metadata, so an unchanged instance produces a byte-identical
# file and "did anything actually change?" is answerable with a diff.
CONTENT="# Managed by deploy/scripts/sync_runtime_host.sh — DO NOT EDIT.
#
# Regenerated from the EC2 instance metadata service at every boot, before
# dc-intern-backend.service starts. Any change made here by hand is lost on the
# next restart. Loaded by systemd AFTER /etc/dc-intern/backend.env, so these two
# values override anything set there.
#
# To add a permanent extra host (a domain name, for example), set
# EXTRA_ALLOWED_HOSTS / EXTRA_CSRF_TRUSTED_ORIGINS in ${CONFIG_FILE}.
ALLOWED_HOSTS=${allowed_hosts}
CSRF_TRUSTED_ORIGINS=${csrf_origins}"

# True when the file on disk already says exactly this. $(cat) strips trailing
# newlines and CONTENT has none, so the comparison is exact.
matches_existing() {
    [[ -f ${OUTPUT_FILE} && -r ${OUTPUT_FILE} ]] || return 1
    [[ $(cat "${OUTPUT_FILE}") == "${CONTENT}" ]]
}

# --------------------------------------------------------------------------
# Emit
# --------------------------------------------------------------------------

if [[ ${MODE} == print-ip ]]; then
    printf '%s\n' "${public_ipv4}"
    exit 0
fi

if [[ ${MODE} == check ]]; then
    printf 'Would write %s:\n\n' "${OUTPUT_FILE}"
    printf '%s\n\n' "${CONTENT}"

    if matches_existing; then
        log 'The current file already matches. Nothing would change.'
    else
        log 'This differs from the current file (or the file does not exist yet).'
    fi

    exit 0
fi

output_dir=$(dirname "${OUTPUT_FILE}")

if [[ ! -d ${output_dir} ]]; then
    (( EUID == 0 )) || fail "${output_dir} does not exist and this is not running as root."
    install -d -m 750 -o root -g "${FILE_OWNER#*:}" "${output_dir}"
fi

if matches_existing; then
    log "${OUTPUT_FILE} is already correct for ${public_ipv4:-<no public ip>} — unchanged."
    exit 0
fi

# Atomic replacement: write a temp file in the SAME directory (so the final
# rename cannot cross a filesystem boundary and therefore cannot degrade into a
# non-atomic copy), set ownership and mode while it is still private, then
# rename over the target. A reader — systemd starting the backend — sees either
# the whole old file or the whole new one, never a half-written one.
tmp_file=''
cleanup() {
    if [[ -n ${tmp_file} && -e ${tmp_file} ]]; then
        rm -f "${tmp_file}"
    fi
}
trap cleanup EXIT

tmp_file=$(mktemp "${output_dir}/.runtime-host.env.XXXXXX")
printf '%s\n' "${CONTENT}" > "${tmp_file}"
chmod "${FILE_MODE}" "${tmp_file}"

if (( EUID == 0 )); then
    chown "${FILE_OWNER}" "${tmp_file}"
else
    warn "Not running as root: leaving ownership of ${OUTPUT_FILE} as $(id -un). On the instance this runs as root, from dc-intern-runtime-host.service."
fi

mv -f "${tmp_file}" "${OUTPUT_FILE}"
tmp_file=''

log "Wrote ${OUTPUT_FILE}"
log "ALLOWED_HOSTS=${allowed_hosts}"
log "CSRF_TRUSTED_ORIGINS=${csrf_origins}"
log 'Restart the backend to pick this up: systemctl restart dc-intern-backend'
