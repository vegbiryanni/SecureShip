# Reading the SecureShip results

## Jenkins rejected the first build

**Files** · [Version pin](../.terraform-version), [preflight](../Jenkinsfile), [build controls](scripts/builds.groovy).

Run the [workflow](../.github/workflows/jenkins-evidence.yml) and open [the first console excerpt](execution-logs/rejected.txt). The expected rejection requires the exact version mismatch, a failed Jenkins result and an empty archive. A network failure or unrelated command error fails this check.

Compare `terraform version` with `cat .terraform-version` on the executor. The runner switches its tool path to 1.16.5 before repeating the job. The [second excerpt](execution-logs/accepted.txt) shows the matching version, passing checks and archive. Compare both source hashes in [builds.json](test-results/builds.json).

## Trivy flagged the earlier image

**Files** · [Baseline report](scan-reports/before.json), [Dockerfile](../Dockerfile), [inventory](scan-reports/inventory.cdx.json).

Repeat section 4 of the [run instructions](README.md) and group findings by package. The updated Dockerfile pins nginx 1.30.9 on Alpine 3.24 and runs `apk upgrade --no-cache` before switching to the nginx user.

| Package | Earlier scan | Updated inventory |
| --- | --- | --- |
| busybox | 1.37.0-r31 | 1.37.0-r35 |
| libssl3 | 3.5.9-r1 | 3.5.10-r0 |
| libxml2 | 2.13.9-r3 | 2.13.9-r5 |

The [updated scan](scan-reports/after.json) returned an empty findings array. Compare the image ID with the inventory's `aquasecurity:trivy:ImageID` property. If counts change, record the new scan time and database timestamp with the new results.

## Jenkins screenshot capture

**Files** · [Workflow setup](../.github/workflows/jenkins-evidence.yml) and [export script](scripts/export.py).

[An earlier run](https://github.com/vegbiryanni/SecureShip/actions/runs/52690293593) stopped while preparing the Chromium client. The workflow now checks `google-chrome --version` and launches the installed Chrome channel through Playwright. If the page cannot load, check the controller readiness flag and login step. Keep the temporary controller directory and browser session private.
