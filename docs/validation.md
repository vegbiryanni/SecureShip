# Validation record

## Configuration and container checks · December 26, 2026

Environment: Windows 11 host; Terraform 1.16.5 with AWS provider 6.74.0; TFLint 0.66.0 (ruleset.aws 0.50.0, ruleset.terraform 0.17.0-bundled); Checkov 3.4.17; Trivy 0.77.0 (vulnerability DB updated 2026-12-26 13:10 UTC; check bundle `sha256:b591e9190cff…`); Docker Engine 29.7.2 / Docker Desktop 4.90.0; Git Bash `sh`.

| Step | Command | Result |
|---|---|---|
| Terraform format | `terraform -chdir=infra fmt -check -recursive` | Passed (exit 0). |
| Lock-file platform check | `terraform -chdir=infra providers lock -platform=linux_amd64 -platform=windows_amd64` | Both platforms were already tracked in `infra/.terraform.lock.hcl`; no changes needed. |
| Terraform init | `terraform -chdir=infra init -backend=false -input=false -lockfile=readonly` | Passed (exit 0); pinned `hashicorp/aws` 6.74.0 reused from the lock file. |
| Terraform validate | `terraform -chdir=infra validate -no-color` | Passed: "Success! The configuration is valid." |
| Terraform tests | `terraform -chdir=infra test -no-color` | Passed: 5 test runs, 0 failed (36 assertions). Covers ECR immutability/KMS/scan-on-push, lifecycle retention, prefix/retention variables, variable validation failures, and IAM trust/permission statements. |
| TFLint | `tflint --init`; `tflint --recursive` | Passed (exit 0); AWS ruleset 0.50.0 installed; 0 issues. |
| Checkov | `checkov -d infra --framework terraform --config-file .checkov.yaml --quiet` | Passed: 33 passed, 0 failed, 0 skipped, 5 resources, 0 parsing errors. |
| Trivy filesystem | `trivy fs --scanners vuln,misconfig,secret --severity HIGH,CRITICAL --exit-code 1 --no-progress --skip-dirs .git --skip-dirs infra/.terraform .` | Passed (exit 0): `Dockerfile`, `infra`, `infra/main.tf` — 0 HIGH/CRITICAL vulnerabilities, misconfigurations, or secrets. |
| Docker build | `docker build --pull --tag secureship:local .` | Passed (exit 0; BuildKit reused cached layers); image 29,354,793 bytes. |
| Trivy image | `trivy image --scanners vuln,misconfig --severity HIGH,CRITICAL --exit-code 1 --no-progress secureship:local` | Passed (exit 0): Alpine 3.24.4, 71 packages, 0 HIGH/CRITICAL vulnerabilities; no config files detected. |
| SBOM | `trivy image --format cyclonedx --output sbom.cdx.json <image>` | Passed (exit 0): CycloneDX 1.7, 72 components, 136,542 bytes. |
| Image digest round-trip | `docker image inspect --format '{{.Id}}' <image>`; `docker save` / `docker load` | Recorded digest and tag matched the built image; save/load preserved the image digest. |
| Container smoke test | `docker run -d -p 18081:8080 secureship:local` plus HTTP and exec checks | Healthy; `GET /` returned HTTP 200 `text/html` (381 bytes, "SecureShip sample"); process ran as `uid=101(nginx)`, `nginx/1.30.9`; `wget` health check exited 0. |

### Jenkinsfile checks

- Jenkins 2.580.3 ran in `jenkins/jenkins:lts-jdk21` with `pipeline-model-definition`, `timestamper` and `ws-cleanup`. The declarative linter at `/pipeline-model-converter/validate` returned `Jenkinsfile successfully validated.`
- Git Bash executed the shell blocks for preflight, Terraform validation, infrastructure policy, source scanning, and image build and scanning. Each returned exit code 0. The ECR publication script passed the `sh -n` syntax check.

### Scanner findings resolved on December 25, 2026

The December 26 rescan confirmed both fixes.

1. **CKV_AWS_136 — ECR repository not encrypted with KMS.** Changed `encryption_configuration` to `encryption_type = "KMS"` with no `kms_key`, using the AWS-managed `aws/ecr` key. Checkov passes with zero skips.
2. **19 HIGH Trivy image findings in `nginx:1.30.8-alpine3.24`.** Affected packages included `busybox`, `busybox-binsh`, `ssl_client`, `libcrypto3`/`libssl3`, and `libxml2`, all with fixed versions available. Bumped to `nginx:1.30.9-alpine3.24` and added `RUN apk upgrade --no-cache` while keeping the base tag pinned. Rebuilt and rescanned: 0 HIGH/CRITICAL findings.

### Release checks

On the Jenkins agents, verify label isolation, artifact transfer, SBOM archiving and workspace cleanup. Confirm that the publisher identity matches the Terraform account output and that the commit tag in ECR identifies the expected image. See the [setup guide](setup.md) for agent configuration.

Checkov policies, TFLint plugins and the Trivy vulnerability database change over time. The recorded results correspond to the versions listed above.
