"""Host and origin configuration parsing.

Kept out of `settings.py` for the same reason `config/database.py` is: the rule
"which hostnames does this deployment answer to" is a plain function that can be
unit-tested without booting a server or touching AWS.

Two values are parsed here, both comma-separated strings from the environment:

* `ALLOWED_HOSTS` — hostnames Django will serve, **no scheme, no port**. A
  request whose `Host` header is not in this list is rejected with
  `DisallowedHost`, which Django turns into a plain **400 Bad Request** for
  every method, GET included. That is exactly the failure this module exists to
  make impossible to hit silently.
* `CSRF_TRUSTED_ORIGINS` — origins allowed to send unsafe requests, **with
  scheme**, e.g. `http://203.0.113.10`.

Two deliberate behaviours:

1. **No wildcard, ever.** `ALLOWED_HOSTS = ['*']` turns off host validation and
   with it Django's protection against Host-header poisoning (password-reset
   links and absolute URLs built from an attacker-supplied host). A `*` in the
   environment is a configuration error and is rejected, not honoured.
2. **Fail loudly in production.** With `DEBUG=False` and no hosts configured,
   the old default of `127.0.0.1,localhost` meant the server started happily and
   returned 400 to every real visitor — a silent outage that looks like an
   application bug. Now it refuses to start and says which variable is missing.

On EC2 these values are not written by hand: `deploy/scripts/sync_runtime_host.sh`
regenerates them from the instance metadata service at every boot, so a new
public IP after a stop/start is picked up automatically. See
`docs/RUNTIME_HOST_SYNC.md`.
"""

from django.core.exceptions import ImproperlyConfigured

# What local development gets when nothing is configured. Only ever applied
# when DEBUG is True — see parse_hosts().
DEFAULT_DEBUG_HOSTS = ('127.0.0.1', 'localhost')

# Accepted schemes for a trusted origin. `ftp://app` and a bare `app` are both
# configuration errors; Django compares the browser's Origin header, which
# always carries a scheme.
VALID_ORIGIN_SCHEMES = ('http://', 'https://')


def _split(raw):
    """Split a comma-separated environment value into clean, unique entries.

    Tolerates the shapes a human actually types into an environment file:
    stray spaces, a trailing comma, an accidental double comma, the same value
    twice. Order is preserved so the most specific host stays first and the
    resulting file is stable — regenerating it from unchanged inputs produces
    a byte-identical result, which is what makes the sync script idempotent.
    """
    entries = []

    for entry in str(raw or '').split(','):
        cleaned = entry.strip()

        if not cleaned or cleaned in entries:
            continue

        entries.append(cleaned)

    return entries


def parse_hosts(raw, *, debug=False, variable_name='ALLOWED_HOSTS'):
    """Return the `ALLOWED_HOSTS` list for `raw`.

    Args:
        raw: the raw environment value, e.g. `'203.0.113.10, localhost'`.
        debug: Django's `DEBUG`. False means production rules apply: an empty
            result is a hard error rather than a quiet localhost-only default.
        variable_name: name used in error messages.

    Returns:
        A list of hostnames, de-duplicated, in the order given.

    Raises:
        ImproperlyConfigured: on a wildcard, on an entry carrying a scheme,
            path or port, or on an empty value when `debug` is False.
    """
    hosts = _split(raw)

    for host in hosts:
        if '*' in host:
            raise ImproperlyConfigured(
                f'{variable_name} contains a wildcard entry ({host!r}). '
                'Wildcards disable Django host validation and are not accepted '
                'by this project; list the exact hostnames instead. On EC2 they '
                'are generated automatically by '
                'deploy/scripts/sync_runtime_host.sh.'
            )

        if '://' in host or '/' in host:
            raise ImproperlyConfigured(
                f'{variable_name} entries must be bare hostnames without a '
                f'scheme or path, but got {host!r}. Use CSRF_TRUSTED_ORIGINS '
                'for values that need a scheme.'
            )

        # Django strips the port before matching, so a port here silently
        # never matches — the same invisible 400 this module guards against.
        # `[::1]` and friends are bracketed, so they are not caught by this.
        if ':' in host and not host.startswith('['):
            raise ImproperlyConfigured(
                f'{variable_name} entries must not include a port, but got '
                f'{host!r}. Django compares the Host header without its port.'
            )

    if hosts:
        return hosts

    if debug:
        return list(DEFAULT_DEBUG_HOSTS)

    raise ImproperlyConfigured(
        f'{variable_name} is empty and DEBUG is False. A production server must '
        'state which hostnames it answers to, otherwise every request from a '
        'browser is rejected with 400. Set it in the server environment — on '
        'EC2 that is /etc/dc-intern/runtime-host.env, written at boot by '
        'deploy/scripts/sync_runtime_host.sh (see docs/RUNTIME_HOST_SYNC.md).'
    )


def parse_origins(raw, *, variable_name='CSRF_TRUSTED_ORIGINS'):
    """Return the `CSRF_TRUSTED_ORIGINS` list for `raw`.

    An empty value is allowed and returns `[]`: Django still accepts unsafe
    requests whose `Origin` matches the request's own host, which covers the
    same-origin React app. The list matters for the admin site and for any
    future second origin.

    Raises:
        ImproperlyConfigured: on a wildcard, a missing scheme, or a path.
    """
    origins = _split(raw)
    validated = []

    for origin in origins:
        if '*' in origin:
            raise ImproperlyConfigured(
                f'{variable_name} contains a wildcard entry ({origin!r}). '
                'List exact origins instead; on EC2 they are generated by '
                'deploy/scripts/sync_runtime_host.sh.'
            )

        if not origin.startswith(VALID_ORIGIN_SCHEMES):
            raise ImproperlyConfigured(
                f'{variable_name} entries must start with http:// or https://, '
                f'but got {origin!r}. Django compares the browser\'s Origin '
                'header, which always carries a scheme.'
            )

        # A trailing slash is a common copy-paste from a browser address bar and
        # would never match an Origin header, so normalise it away rather than
        # rejecting it. Anything deeper is a real mistake.
        normalised = origin.rstrip('/')
        remainder = normalised.partition('://')[2]

        if '/' in remainder:
            raise ImproperlyConfigured(
                f'{variable_name} entries must be scheme + host only, with no '
                f'path, but got {origin!r}.'
            )

        if not remainder:
            raise ImproperlyConfigured(
                f'{variable_name} entry {origin!r} has a scheme but no host.'
            )

        if normalised not in validated:
            validated.append(normalised)

    return validated
