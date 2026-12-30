"""Export the package inventory and capture the job page on the disposable controller."""
from pathlib import Path
import json
import os
import re

from playwright.sync_api import sync_playwright

out = Path(os.environ['CAPTURE'])
bom = json.loads((Path(os.environ['SHORT_HOME']) / 'sbom.cdx.json').read_text())
for component in bom['components']:
    component.pop('supplier', None)
image = bom['metadata']['component']
image['properties'] = [p for p in image['properties'] if 'maintainer' not in p['name'].lower()]
data = json.dumps(bom, indent=2)
if re.search(r'[\w.+-]+@[\w.-]+\.[a-zA-Z]+', data):
    raise ValueError('Check inventory contact fields before export')
(out / 'inventory.cdx.json').write_text(data + '\n')
print('CycloneDX', bom['specVersion'], 'components', len(bom['components']))

with sync_playwright() as client:
    browser = client.chromium.launch(channel='chrome')
    page = browser.new_page(viewport={'width': 1420, 'height': 880})
    base = 'http://127.0.0.1:18888'
    page.goto(base + '/login')
    page.locator('input[name="j_username"]').fill('review')
    page.locator('input[name="j_password"]').fill(os.environ['JENKINS_ADMIN_PASSWORD'])
    page.locator('button[type="submit"], input[type="submit"]').first.click()
    page.wait_for_selector('input[name="j_password"]', state='detached', timeout=20000)
    page.goto(base + '/job/SecureShip-review/')
    page.locator('body').get_by_text('SecureShip-review', exact=False).first.wait_for(state='attached')
    page.evaluate('document.fonts.ready')
    page.wait_for_timeout(2000)
    assert '/login' not in page.url
    page.screenshot(path=out / 'jenkins.png', animations='disabled',
                    mask=[page.locator('header a[href*="/user/"]')])
    browser.close()
