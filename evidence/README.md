# SecureShip test evidence

[Workflow run](https://github.com/vegbiryanni/SecureShip/actions/runs/52690712511) · [Tested source](https://github.com/vegbiryanni/SecureShip/tree/a5e8a64d8039f1fa682522e0185224cfee9e8661) · [Job records](test-results/actions.json) · [Troubleshooting](troubleshooting.md)

On December 30, 2026 UTC, Jenkins rejected the wrong Terraform version and then passed the same source with the pinned version. Trivy reported **19 HIGH findings in the earlier image and zero HIGH or CRITICAL findings in the updated image**.

## Scanner terminal results

[Actions run 52693282267](https://github.com/vegbiryanni/SecureShip/actions/runs/52693282267) · [Source 1ba7a59a8bee](https://github.com/vegbiryanni/SecureShip/tree/1ba7a59a8bee687a0759d8826a1c562af0c970c0) · December 30, 2026 UTC

**Files** · [Workflow](../.github/workflows/scanner-terminal.yml), [capture script](terminal/scan.sh), [Checkov settings](../.checkov.yaml) and [TFLint rules](../.tflint.hcl). Checkov reads [infra](../infra/). Trivy scans the source tree, then the image built from the [Dockerfile](../Dockerfile) with `docker build --pull -t secureship:review .`.

**Repeat the scans** · Open **Actions → Scanner terminal evidence → Run workflow** and choose the branch. The job runs Checkov 3.4.17, TFLint 0.66.0 with AWS ruleset 0.50.0 and Trivy 0.77.0 inside xterm. Download `scanner-results` from the completed run. Each PNG shows the command, revision, UTC time and terminal output. Trivy renders its table from the same scan that produced the JSON summary.

| Scan | Result | Evidence |
| --- | --- | --- |
| Checkov | 34 passed, 0 failed, 0 skipped | [Terminal](screenshots/checkov.png) · [JSON](scan-reports/terminal/checkov.json) |
| TFLint | 0 issues, 0 errors | [Terminal](screenshots/tflint.png) · [JSON](scan-reports/terminal/tflint.json) |
| Trivy source | 0 HIGH or CRITICAL findings | [Terminal](screenshots/trivy-fs.png) · [JSON](scan-reports/terminal/trivy-fs.json) |
| Trivy image | 0 HIGH or CRITICAL findings | [Terminal](screenshots/trivy-image.png) · [JSON](scan-reports/terminal/trivy-image.json) |

## 1. Exercise both Jenkins outcomes

**Files** · [Workflow](../.github/workflows/jenkins-evidence.yml), [controller startup](scripts/jenkins.sh), [job definition](scripts/builds.groovy), [pipeline](../Jenkinsfile), [version pin](../.terraform-version).

Open **Actions → SecureShip Jenkins evidence → Run workflow** on the branch to test. Alternatively, run the first command below to test current main. The second inspects the recorded execution at `a5e8a64d8039f1fa682522e0185224cfee9e8661`.

```sh
gh workflow run jenkins-evidence.yml --repo vegbiryanni/SecureShip --ref main
gh run view 52690712511 --repo vegbiryanni/SecureShip
```

The workflow starts Jenkins 2.580.3 on a disposable Ubuntu runner with Java 21, Docker 29.4.2 and Playwright 1.58.0. The controller runs both builds on its own executor under the `secureship-unprivileged` label. The script starts the job twice against the same Git revision and checks each outcome.

| Build | How to exercise it | Observed result |
| --- | --- | --- |
| [#1 · rejection](execution-logs/rejected.txt) | Put Terraform 1.16.4 first on PATH while keeping the 1.16.5 pin | Preflight exited 1 with the exact mismatch. Jenkins recorded FAILURE and archived zero files. |
| [#2 · acceptance](execution-logs/accepted.txt) | Select Terraform 1.16.5 and rerun the job | Jenkins recorded SUCCESS after Terraform, IaC and source checks, the image build, scan and archive. |

[Build records](test-results/builds.json) include start times, durations, revision, Jenkins version and artifact names. The linked console excerpts cover the version check or the checks through archiving, plus the final status.

![Jenkins job history for SecureShip-review](screenshots/jenkins.png)

## 2. Check infrastructure, input rejection and policy

**Files** · [Terraform configuration](../infra/), [test cases](../infra/tests/secureship.tftest.hcl), [provider lock](../infra/.terraform.lock.hcl), [TFLint rules](../.tflint.hcl), [Checkov configuration](../.checkov.yaml).

Start at the repository root. Use Terraform 1.16.5, AWS provider 6.74.0, TFLint 0.66.0 and Checkov 3.4.17. The separate JUnit and JSON capture used [64e53aa](https://github.com/vegbiryanni/SecureShip/tree/64e53aaa58583e0b53abc699ac52b91dbd790e5b) on the same date. The infrastructure and policy inputs are identical across these revisions.

```sh
terraform -chdir=infra fmt -check -recursive
terraform -chdir=infra init -backend=false -input=false -lockfile=readonly
terraform -chdir=infra validate -json > validate.json
terraform -chdir=infra test -no-color -junit-xml=terraform.xml
grep -Ec '^[[:space:]]*assert[[:space:]]*\{' infra/tests/secureship.tftest.hcl
tflint --init --config="$PWD/.tflint.hcl"
tflint --recursive --config="$PWD/.tflint.hcl"
checkov -d infra --framework terraform --config-file .checkov.yaml --quiet -o json > checkov.json
```

[Validation](test-results/ship-validate.json) returned zero errors and warnings. [All five tests](test-results/ship-terraform.xml) passed across 36 assertions, including rejection of invalid prefixes and retention counts. [Checkov](scan-reports/ship-checkov.json) passed 34 checks with zero failures or skips. [Terraform output](execution-logs/ship-terraform.txt)

## 3. Verify the running container

**Files** · [Dockerfile](../Dockerfile), [nginx.conf](../nginx.conf), [expected page](../app/index.html), [automated checks](scripts/images.py).

Run from the tested checkout with Docker running and loopback port 19080 free. The workflow checks the image ID against the Jenkins archive before starting the container. To repeat the HTTP and user checks independently, run the block in a Bash subshell.

```bash
(
  set -eu
  tag="secureship:$(git rev-parse HEAD)"
  docker build --pull -t "$tag" .
  cid=$(docker run -d --rm -p 127.0.0.1:19080:8080 "$tag")
  trap 'docker stop "$cid" >/dev/null' EXIT
  for i in {1..60}; do
    health=$(docker inspect -f '{{.State.Health.Status}}' "$cid")
    [ "$health" = healthy ] && break
    sleep 1
  done
  test "$health" = healthy
  test "$(docker exec "$cid" id -u)" = 101
  test "$(curl -fsS -o response.html -w '%{http_code}' http://127.0.0.1:19080/)" = 200
  cmp app/index.html response.html
)
```

[Health report](test-results/health.json) · Docker reported healthy. The process ran as UID 101 and the HTTP 200 response matched the checked-in HTML byte for byte.

## 4. Compare vulnerable and patched packages

**Files** · [Earlier Dockerfile](https://github.com/vegbiryanni/SecureShip/blob/4bfcbec713a59b5e50cef7fed62876b35f57f1d5/Dockerfile), [updated Dockerfile](../Dockerfile), [comparison script](scripts/images.py).

Use the image from section 3 and a full Git history. Build the earlier Dockerfile with the same application files, then scan both images with Trivy 0.77.0 and one database snapshot.

```sh
git show 4bfcbec713a59b5e50cef7fed62876b35f57f1d5:Dockerfile | docker build -t secureship:before -f - .
trivy image --download-db-only
for tag in before "$(git rev-parse HEAD)"
do
  trivy image --skip-db-update --scanners vuln,misconfig --severity HIGH,CRITICAL --format json --output "$tag.json" "secureship:$tag"
done
```

| Image | HIGH | CRITICAL |
| --- | ---: | ---: |
| [nginx 1.30.8 on Alpine 3.24](scan-reports/before.json) | 19 | 0 |
| [nginx 1.30.9 with Alpine package upgrades](scan-reports/after.json) | 0 | 0 |

The reports retain image IDs, scan times, installed versions and available fixes. Each affected package and vulnerability pair counts once. [Tool and database versions](execution-logs/versions.txt) help explain differences when package repositories or advisories change.

## 5. Inspect the software bill of materials

**Files** · [Jenkins image stage](../Jenkinsfile), [archive checks](scripts/builds.groovy), [inventory export](scripts/export.py).

Use the image from section 3. Generate a local CycloneDX document and count its components. The workflow checks the archived tag against the Git revision and removes supplier and maintainer contact fields before uploading the inventory.

```sh
trivy image --format cyclonedx --output sbom.cdx.json "secureship:$(git rev-parse HEAD)"
jq '.specVersion, (.components | length)' sbom.cdx.json
```

The [sanitized CycloneDX 1.7 inventory](scan-reports/inventory.cdx.json) lists **72 components**. Its image ID matches the updated scan.

To verify the archived image against the two committed reports from the repository root, run this check with jq. A matching pair returns `true` and exit code 0.

```sh
jq -e --slurpfile scan evidence/scan-reports/after.json '
  any(.metadata.component.properties[]; .name == "aquasecurity:trivy:ImageID" and .value == $scan[0].image)
' evidence/scan-reports/inventory.cdx.json
```
