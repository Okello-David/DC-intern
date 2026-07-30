#!/usr/bin/env bash
#
# Prove the deployment is actually working, from the instance, in one command.
#
# Run it from a Session Manager shell as ec2-user, after a deployment and again
# after any stop/start:
#
#   /opt/dc-intern/deploy/scripts/verify_deployment.sh
#
# It is read-only apart from one thing: it POSTs a throwaway student profile to
# prove writes work end to end, then DELETEs it. Nothing else in the database is
# touched, and the record it creates is clearly labelled.
#
# It prints no secret. The only environment file it reads is
# /etc/dc-intern/runtime-host.env, which by design contains nothing but public
# addresses; /etc/dc-intern/backend.env is never opened.
#
# Exit status is 0 only if every check passed, so it is safe to use as a gate.

set -Eeuo pipefail
IFS=$'\n\t'

# Never add `set -x` here either.

APP_ROOT="${APP_ROOT:-/opt/dc-intern}"
RUNTIME_HOST_FILE="${RUNTIME_HOST_FILE:-/etc/dc-intern/runtime-host.env}"
HOST_SYNC_SCRIPT="${APP_ROOT}/deploy/scripts/sync_runtime_host.sh"
WEB_ROOT="${WEB_ROOT:-/var/www/dc-intern}"
BACKEND_SERVICE=dc-intern-backend
HOST_SYNC_SERVICE=dc-intern-runtime-host
CURL_TIMEOUT="${CURL_TIMEOUT:-15}"

passed=0
failed=0

pass() { printf '  \033[32mPASS\033[0m  %s\n' "$1"; passed=$(( passed + 1 )); }
miss() { printf '  \033[31mFAIL\033[0m  %s\n' "$1"; failed=$(( failed + 1 )); }
note() { printf '        %s\n' "$1"; }
head2() { printf '\n\033[1m%s\033[0m\n' "$1"; }

# HTTP status for a request, or 000 if the request could not be made at all.
status_of() {
    curl --silent --output /dev/null --max-time "${CURL_TIMEOUT}" \
         --write-out '%{http_code}' "$@" || printf '000'
}

check_status() {
    local label=$1 expected=$2
    shift 2
    local actual
    actual=$(status_of "$@")

    if [[ ${actual} == "${expected}" ]]; then
        pass "${label} (HTTP ${actual})"
    else
        miss "${label} (expected HTTP ${expected}, got ${actual})"
    fi
}

# --------------------------------------------------------------------------
head2 '1. systemd units'
# --------------------------------------------------------------------------

if systemctl is-active --quiet "${HOST_SYNC_SERVICE}"; then
    pass "${HOST_SYNC_SERVICE} succeeded this boot"
else
    miss "${HOST_SYNC_SERVICE} is not active — ALLOWED_HOSTS may be stale"
    note "sudo journalctl -u ${HOST_SYNC_SERVICE} -b"
fi

if systemctl is-active --quiet "${BACKEND_SERVICE}"; then
    pass "${BACKEND_SERVICE} is running"
else
    miss "${BACKEND_SERVICE} is not running"
    note "sudo journalctl -u ${BACKEND_SERVICE} -n 50"
fi

if systemctl is-active --quiet nginx; then
    pass 'nginx is running'
else
    miss 'nginx is not running'
fi

if sudo nginx -t > /dev/null 2>&1; then
    pass 'nginx configuration is valid (nginx -t)'
else
    miss 'nginx -t failed'
    note 'sudo nginx -t'
fi

# --------------------------------------------------------------------------
head2 '2. Runtime host configuration'
# --------------------------------------------------------------------------

public_ip=''
if [[ -x ${HOST_SYNC_SCRIPT} ]]; then
    public_ip=$("${HOST_SYNC_SCRIPT}" --print-public-ip 2>/dev/null || true)
fi

if [[ -n ${public_ip} ]]; then
    pass "Instance metadata reports public IPv4 ${public_ip}"
else
    miss 'Could not read a public IPv4 from the instance metadata service'
fi

if [[ -r ${RUNTIME_HOST_FILE} ]]; then
    # Public addresses only — this file holds no secret.
    allowed_line=$(grep -E '^ALLOWED_HOSTS=' "${RUNTIME_HOST_FILE}" || true)
    csrf_line=$(grep -E '^CSRF_TRUSTED_ORIGINS=' "${RUNTIME_HOST_FILE}" || true)

    if [[ -n ${public_ip} && ${allowed_line} == *"${public_ip}"* ]]; then
        pass "${RUNTIME_HOST_FILE} contains the current public IP"
    else
        miss "${RUNTIME_HOST_FILE} does not contain the current public IP"
        note "sudo systemctl restart ${HOST_SYNC_SERVICE} && sudo systemctl restart ${BACKEND_SERVICE}"
    fi

    if [[ ${allowed_line} == *'*'* || ${csrf_line} == *'*'* ]]; then
        miss 'A wildcard host is configured — host validation would be disabled'
    else
        pass 'No wildcard in ALLOWED_HOSTS or CSRF_TRUSTED_ORIGINS'
    fi

    note "${allowed_line}"
    note "${csrf_line}"
else
    miss "${RUNTIME_HOST_FILE} is missing or unreadable"
fi

# What the RUNNING Gunicorn process actually has in its environment — the file
# on disk can be right while the service still runs with the old value.
#
# `systemctl show --property=Environment` is not usable for this: it reports
# Environment= directives only, never EnvironmentFile contents. So read the
# process environment directly. That environment also holds SECRET_KEY and
# DB_PASSWORD, which is why it goes straight into `grep -q` — nothing is
# printed, nothing is stored, and only a yes/no comes back out.
main_pid=$(systemctl show "${BACKEND_SERVICE}" --property=MainPID --value 2>/dev/null || printf '0')

if [[ -n ${public_ip} && ${main_pid} =~ ^[0-9]+$ && ${main_pid} -gt 0 ]]; then
    if sudo tr '\0' '\n' < "/proc/${main_pid}/environ" 2>/dev/null \
            | grep -q "^ALLOWED_HOSTS=.*${public_ip}"; then
        pass "The running backend process has the current public IP in ALLOWED_HOSTS"
    else
        miss "The running backend process does NOT have the current public IP in ALLOWED_HOSTS"
        note "sudo systemctl restart ${BACKEND_SERVICE}"
    fi
else
    miss 'Could not inspect the running backend process environment'
fi

# --------------------------------------------------------------------------
head2 '3. API through Nginx, addressed by the public IP'
# --------------------------------------------------------------------------
# Deliberately not 127.0.0.1: the whole bug was that requests carrying the
# public address in the Host header were rejected. Curling loopback would have
# passed happily throughout the outage. The connection still goes to the local
# Nginx (--resolve keeps the traffic on the box) but the Host header is the
# public one, exactly as a browser sends it.

if [[ -n ${public_ip} ]]; then
    base="http://${public_ip}"
    resolve=(--resolve "${public_ip}:80:127.0.0.1")

    check_status 'GET /api/health/'   200 "${resolve[@]}" "${base}/api/health/"
    check_status 'GET /api/profiles/' 200 "${resolve[@]}" "${base}/api/profiles/"
    check_status 'GET / (frontend)'   200 "${resolve[@]}" "${base}/"

    # A valid write, then remove it again.
    payload='{"full_name":"Deployment Verification","field_of_study":"Computer Science","year_of_study":"Year 3","career_interest":"Verification","internship_goal":"Temporary record created by verify_deployment.sh"}'

    created=$(curl --silent --max-time "${CURL_TIMEOUT}" "${resolve[@]}" \
                   --header 'Content-Type: application/json' \
                   --data "${payload}" \
                   --write-out '\n%{http_code}' \
                   "${base}/api/profiles/" || printf '\n000')
    created_status=${created##*$'\n'}
    created_body=${created%$'\n'*}

    if [[ ${created_status} == 201 ]]; then
        pass 'POST /api/profiles/ with valid data (HTTP 201)'
    else
        miss "POST /api/profiles/ with valid data (expected HTTP 201, got ${created_status})"
    fi

    # Clean up the throwaway record so verification leaves no trace.
    new_id=$(printf '%s' "${created_body}" \
             | sed -n 's/.*"id"[[:space:]]*:[[:space:]]*\([0-9]\{1,\}\).*/\1/p' \
             | head -n 1)

    if [[ ${created_status} == 201 && -n ${new_id} ]]; then
        delete_status=$(status_of "${resolve[@]}" --request DELETE "${base}/api/profiles/${new_id}/")
        if [[ ${delete_status} == 204 ]]; then
            pass "Verification profile ${new_id} deleted again (HTTP 204)"
        else
            miss "Could not delete verification profile ${new_id} (HTTP ${delete_status}) — remove it by hand"
        fi
    fi

    # Serializer validation must still reject bad input with a 400. This is the
    # check that proves the fix did not simply make all 400s disappear.
    check_status 'POST /api/profiles/ with invalid data still returns 400' 400 \
        "${resolve[@]}" --header 'Content-Type: application/json' \
        --data '{"full_name":"","career_interest":"","internship_goal":""}' \
        "${base}/api/profiles/"

    # An unknown Host must still be refused. Host validation is on, not bypassed.
    check_status 'Request with an untrusted Host is rejected' 400 \
        --resolve 'not-a-trusted-host.example:80:127.0.0.1' \
        'http://not-a-trusted-host.example/api/profiles/'
else
    miss 'Skipped the HTTP checks: no public IPv4 to address the instance by'
fi

# --------------------------------------------------------------------------
head2 '4. Frontend bundle'
# --------------------------------------------------------------------------

if [[ -d ${WEB_ROOT} ]]; then
    if [[ -f ${WEB_ROOT}/index.html ]]; then
        pass "${WEB_ROOT}/index.html is published"
    else
        miss "${WEB_ROOT}/index.html is missing — run deploy/scripts/deploy_frontend.sh"
    fi

    if grep -rq '127\.0\.0\.1:8000' "${WEB_ROOT}" 2>/dev/null; then
        miss 'The published bundle contains 127.0.0.1:8000 — it was built with a dev API URL'
    else
        pass 'The published bundle contains no localhost API address'
    fi

    if grep -rqE 'https?://[0-9]{1,3}(\.[0-9]{1,3}){3}' "${WEB_ROOT}" 2>/dev/null; then
        miss 'The published bundle hard-codes an IP address — it should call the relative /api'
    else
        pass 'The published bundle hard-codes no IP address (relative /api)'
    fi
else
    miss "${WEB_ROOT} does not exist"
fi

# --------------------------------------------------------------------------
printf '\n'
if (( failed == 0 )); then
    printf '\033[32m%d checks passed, 0 failed.\033[0m\n' "${passed}"
    exit 0
fi

printf '\033[31m%d checks passed, %d FAILED.\033[0m\n' "${passed}" "${failed}"
printf 'Logs: sudo journalctl -u %s -b ; sudo journalctl -u %s -n 50\n' \
       "${HOST_SYNC_SERVICE}" "${BACKEND_SERVICE}"
exit 1
