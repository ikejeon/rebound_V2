#!/usr/bin/env python3
"""Read-only HTTP checks against a running bootstrap API; no external packages.

Set REBOUND_BETA_KEY when the API requires a beta access key.
"""
import json
import os
from urllib.request import Request, urlopen

base = os.environ.get('REBOUND_SMOKE_URL', 'http://127.0.0.1:8087/api/v1').rstrip('/')
headers = {'Content-Type': 'application/json'}
if key := os.environ.get('REBOUND_BETA_KEY'):
    headers['Authorization'] = f'Bearer {key}'


def request(path, body=None):
    data = None if body is None else json.dumps(body).encode()
    req = Request(base + path, data=data, headers=headers)
    with urlopen(req, timeout=15) as response:
        return json.load(response)


lookup = request('/products/lookup?barcode=8809416470009&market=US')
assert lookup['requiresConfirmation']
formula = lookup['candidates'][0]
draft = {
    'formulaId': formula['id'], 'category': 'essence',
    'useType': 'leave_on', 'confirmed': True, 'market': 'US',
}
resolved = request('/formulas/resolve', draft)
assert not resolved['unresolved']
body = {
    'formula': draft,
    'profile': {'skinType': 'dry', 'avoidIngredients': ['Phenoxyethanol'], 'observations': []},
    'goals': ['hydration', 'sensitivity'],
}
assessment = request('/assessments', body)
assert assessment['overallScore'] is None
assert assessment['status'] == 'conditional'
assert any(f['kind'] == 'avoidance_conflict' for f in assessment['findings'])
assert request('/assessments', body)['id'] == assessment['id']
assert request('/evidence/fda-labeling-2026-09')['url'].startswith('https://www.fda.gov/')
named = [request('/assessments', {
    'formula': {'ingredientsText': 'Squalane', 'category': 'face_oil',
                'useType': 'leave_on', 'confirmed': True, 'market': 'US', 'labelName': name},
    'goals': ['hydration'],
}) for name in ('First oil', 'Second oil')]
assert named[0]['formula']['name'] == 'First oil'
assert named[0]['formula']['hash'] == named[1]['formula']['hash']
assert named[0]['id'] != named[1]['id']
print('PASS: lookup, resolution, missing scores, conflict, replay, evidence and product identity')
