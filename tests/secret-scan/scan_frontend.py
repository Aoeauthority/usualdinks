#!/usr/bin/env python3
"""N8: no privileged credential VALUES in frontend source or build output.

Looks for credential values (not words): Supabase secret keys, JWTs whose role is not
'anon', Postgres URLs with passwords, Resend / Stripe / Turnstile secrets, and committed
.env files. Mentions of the words "service_role" or "sb_secret_" (for example in guard code
or in the supabase-js library) are not findings.

Usage: scan_frontend.py <dir> [<dir> ...]     exit 1 on any finding
"""
import base64, json, os, re, sys

PATTERNS = {
    'supabase secret key': re.compile(r'sb_secret_[A-Za-z0-9_\-]{16,}'),
    'postgres url with password': re.compile(r'postgres(?:ql)?://[^:\s/"\'`]+:[^@\s"\'`]{6,}@[^\s"\'`]+'),
    'resend api key': re.compile(r'\bre_[A-Za-z0-9]{8,}_[A-Za-z0-9]{8,}'),
    'stripe secret key': re.compile(r'\b(?:sk|rk)_(?:live|test)_[A-Za-z0-9]{16,}'),
    'turnstile secret': re.compile(r'\b0x4AAAAAAA[A-Za-z0-9_\-]{20,}'),
    'named secret assignment': re.compile(r'(?:SERVICE_ROLE_KEY|SUPABASE_SECRET_KEY|DB_PASSWORD|RESEND_API_KEY|TURNSTILE_SECRET_KEY)\s*[=:]\s*["\']?[A-Za-z0-9_\-\.]{12,}'),
}
JWT = re.compile(r'eyJ[A-Za-z0-9_\-]{8,}\.(eyJ[A-Za-z0-9_\-]{8,})\.[A-Za-z0-9_\-]{8,}')
SKIP_DIRS = {'node_modules', '.git'}
TEXT_EXT = {'.js', '.mjs', '.cjs', '.ts', '.tsx', '.jsx', '.json', '.jsonc', '.html', '.css', '.map', '.txt', '.env', '.md', '.svg', '.yml', '.yaml',
            '.sh', '.sql', '.py', '.toml'}
# Documentation placeholders such as [YOUR-PASSWORD] or <password> are not credentials.
PLACEHOLDER_PW = re.compile(r'^(\[[A-Z0-9_\- ]*PASSWORD[A-Z0-9_\- ]*\]|<[a-z0-9_\- ]+>)$')

def jwt_role(segment):
    try:
        pad = '=' * (-len(segment) % 4)
        return json.loads(base64.urlsafe_b64decode(segment + pad)).get('role')
    except Exception:
        return None

def scan(root):
    findings = []
    for dirpath, dirnames, filenames in os.walk(root):
        dirnames[:] = [d for d in dirnames if d not in SKIP_DIRS]
        for name in filenames:
            path = os.path.join(dirpath, name)
            if name.startswith('.env') and name != '.env.example':
                findings.append((path, 'committed env file', name))
                continue
            if os.path.splitext(name)[1] not in TEXT_EXT and not name.startswith('.env'):
                continue
            try:
                text = open(path, encoding='utf-8', errors='ignore').read()
            except OSError:
                continue
            for label, rx in PATTERNS.items():
                for m in rx.finditer(text):
                    if label == 'postgres url with password':
                        pw = m.group(0).split('://', 1)[1].split('@', 1)[0].split(':', 1)[1]
                        host = m.group(0).split('@', 1)[1].split('/', 1)[0].split(':', 1)[0]
                        # Placeholders, and the public default of the LOCAL Supabase CLI stack
                        # (postgres:postgres on loopback), are not credentials.
                        if PLACEHOLDER_PW.match(pw) or (pw == 'postgres' and host in ('127.0.0.1', 'localhost')):
                            continue
                    findings.append((path, label, m.group(0)[:24] + '…'))
            for m in JWT.finditer(text):
                role = jwt_role(m.group(1))
                if role not in (None, 'anon'):
                    findings.append((path, f'JWT with role {role}', m.group(0)[:24] + '…'))
    return findings

def main():
    roots = sys.argv[1:] or ['.']
    findings = [f for r in roots for f in scan(r)]
    for path, label, sample in findings:
        print(f'FINDING {label}: {path} ({sample})')
    print(('N8 FAIL' if findings else 'N8 PASS') + f': scanned {", ".join(roots)}; {len(findings)} credential value(s) found')
    sys.exit(1 if findings else 0)

if __name__ == '__main__':
    main()
