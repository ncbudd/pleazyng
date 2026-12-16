"""Check the public sandbox without submitting a payment or logging identifiers."""
import re

import requests


def require(condition, reason):
    if not condition:
        raise SystemExit(reason)


def get(path, expected, **kwargs):
    try:
        response = requests.get('https://billing.pleazyng.app' + path,
                                timeout=10, allow_redirects=False, **kwargs)
    except requests.RequestException:
        raise SystemExit(f'{path}: request failed') from None
    require(response.status_code == expected, f'{path}: HTTP {response.status_code}')
    return response


get('/health', 200)
page = '/paymentwall/lg/sandbox'
response = get(page, 200)
require('no-store' in response.headers.get('Cache-Control', ''), 'Checkout is cacheable')
uid = re.search(r'data-sandbox-uid="([0-9a-f]{32})"', response.text)
require(uid, 'Missing session')
nonce = re.search(r'nonce="([0-9a-f]{36})"', response.text)
require(nonce and "'nonce-" + nonce[1] + "'" in response.headers.get('Content-Security-Policy', ''),
        'Unexpected checkout nonce')
status = get(page + '/status', 200, params={'uid': uid[1]})
require(status.json() == {'sandbox': True, 'delivered': False}, 'Unexpected new session state')
get(page + '/status', 400)
get(page, 403, headers={'Origin': 'https://example.org'})
get('/paymentwall/lg/pingback', 403)
get('/lg/paymentwall/entitlement', 503)
get('/account/v1/capabilities', 404)
print('Public sandbox, session storage and payment gates passed.')
