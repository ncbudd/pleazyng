"""Upload only. Receive the project key and signing secret on separate stdin lines."""
import argparse
import json
import os
from pathlib import Path
import re
import subprocess
import sys

import requests

parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument('--initial', action='store_true')
parser.add_argument('--upgrade-v1', action='store_true')
parser.add_argument('--keep-secrets', action='store_true')
args = parser.parse_args()
root = Path(__file__).resolve().parent
account = os.environ['CLOUDFLARE_ACCOUNT_ID']
if not re.fullmatch('[0-9a-f]{32}', account):
    sys.exit('Invalid account ID')
url = f'https://api.cloudflare.com/client/v4/accounts/{account}/workers/scripts/pleazyng-billing'
headers = {'Authorization': 'Bearer ' + os.environ['CLOUDFLARE_ACCOUNT_API_TOKEN']}
project, secret = ('', '') if args.keep_secrets else sys.stdin.read().splitlines()
if not args.keep_secrets and (not re.fullmatch('[A-Za-z0-9_-]{1,128}', project) or len(secret) < 16):
    sys.exit('Missing provider configuration')
page = subprocess.check_output(['go', 'run', 'render.go'], cwd=root, text=True)
if any(tag not in page for tag in ('__PROJECT__', '__UID__', '__NONCE__')):
    sys.exit('Unexpected checkout template')
bindings = [
    {'type': 'secret_text', 'name': 'SECRET', 'text': secret},
    {'type': 'secret_text', 'name': 'PROJECT', 'text': project},
    {'type': 'plain_text', 'name': 'PAGE', 'text': page},
    {'type': 'durable_object_namespace', 'name': 'SANDBOX', 'class_name': 'Sandbox'},
]
if args.keep_secrets:
    bindings = [b for b in bindings if b['type'] != 'secret_text']
bindings.append({'type': 'durable_object_namespace', 'name': 'ACCOUNTS', 'class_name': 'Accounts'})
for name, namespace, limit in [('ACCOUNT_LIMIT', '182794', 60), ('IP_LIMIT', '182792', 30), ('PING_LIMIT', '182793', 120)]:
    bindings.append({'type': 'ratelimit', 'name': name, 'namespace_id': namespace,
                     'simple': {'limit': limit, 'period': 60}})
metadata = {
    'keep_bindings': ['secret_text'], 'main_module': 'worker.mjs', 'compatibility_date': '2026-11-06',
    'compatibility_flags': ['nodejs_compat'], 'bindings': bindings,
    'observability': {'enabled': False, 'logs': {'enabled': False, 'invocation_logs': False,
                      'persist': False}, 'traces': {'enabled': False, 'persist': False}},
}
if args.initial:
    metadata['migrations'] = {'new_tag': 'v2', 'new_sqlite_classes': ['Sandbox', 'Accounts']}
elif args.upgrade_v1:
    metadata['migrations'] = {'old_tag': 'v1', 'new_tag': 'v2', 'new_sqlite_classes': ['Accounts']}
files = {'metadata': (None, json.dumps(metadata), 'application/json'),
         'worker.mjs': ('worker.mjs', (root / 'worker.mjs').read_bytes(), 'application/javascript+module')}
for name in ('accounts.mjs', 'stores.mjs', 'claim.mjs'):
    files[name] = (name, (root / name).read_bytes(), 'application/javascript+module')
response = requests.put(url, headers=headers, files=files, timeout=45, allow_redirects=False)
result = response.json()
if not result.get('success'):
    sys.exit('Upload failed: ' + str([e.get('code') for e in result.get('errors', [])]))
print('Uploaded pleazyng-billing', result['result'].get('etag'))
