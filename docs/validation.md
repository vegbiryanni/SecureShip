# Validation record

## Local run — 2026-12-26 (no AWS account, no Jenkins controller)

Environment: Windows 11 host; Terraform 1.16.5 with AWS provider 6.74.0; TFLint 0.66.0 (ruleset.aws 0.50.0, ruleset.terraform 0.17.0-bundled); Checkov 3.4.17; Trivy 0.77.0 (vulnerability DB updated 2026-12-26 13:10 UTC; check bundle `sha256:b591e9190cff…`); Docker Engine 29.7.2 / Docker Desktop 4.90.0; Git Bash `sh`. No AWS credentials were configured and no `terraform plan`/`apply` was run.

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

### Jenkinsfile validation (not a Jenkins build)

- **Declarative linter:** Jenkins 2.580.3 in a temporary `jenkins/jenkins:lts-jdk21` container with `pipeline-model-definition`, `timestamper`, and `ws-cleanup` installed via `jenkins-plugin-cli`; posting the Jenkinsfile to `/pipeline-model-converter/validate` returned `Jenkinsfile successfully validated.` This checks declarative structure, not execution.
- **Local shell stage execution:** the five `sh` stage blocks were extracted from the Jenkinsfile and the non-publishing blocks were executed with Git Bash `sh` on the Windows host. Preflight, Terraform validation, IaC security gate, Source security gate, and Build and scan image all exited 0. The Publish to ECR block passed `sh -n` syntax checking only and was not executed (no AWS credentials or approval).
- **Not exercised this way:** Jenkins agents/labels, `stash`/`unstash`, `archiveArtifacts`, `cleanWs`, Jenkins environment persistence, credential isolation, and the ECR push itself. These require a configured Jenkins controller and agents.

### Findings found and remediated in the prior run (2026-12-25)

No new scanner findings were found on 2026-12-26. The fixes below from the prior local run remain in this build:

1. **CKV_AWS_136 — ECR repository not encrypted with KMS.** Changed `encryption_configuration` to `encryption_type = "KMS"` with no `kms_key`, using the AWS-managed `aws/ecr` key. Checkov passes with zero skips.
2. **19 HIGH Trivy image findings in `nginx:1.30.8-alpine3.24`.** Affected packages included `busybox`, `busybox-binsh`, `ssl_client`, `libcrypto3`/`libssl3`, and `libxml2`, all with fixed versions available. Bumped to `nginx:1.30.9-alpine3.24` and added `RUN apk upgrade --no-cache` while keeping the base tag pinned. Rebuilt and rescanned: 0 HIGH/CRITICAL findings.

### Not run / still pending

- Full pipeline execution on a real Jenkins controller with unprivileged and publisher agents, including artifact stashing/archiving, workspace cleanup, agent isolation, and environment/credential handling. The Jenkinsfile has not been executed as a Jenkins build.
- Linux build/scan/publisher agent runs. Local execution was on Windows; the lock file was verified for `linux_amd64` and `windows_amd64`, but no Linux agent run was performed.
- `terraform plan`/`apply` against AWS, IAM role attachment, ECR authentication, and an authorized test push in a sandbox AWS account. The Publish to ECR stage was not executed.

Checkov, TFLint, and Trivy use network-fed policies, plugins, and vulnerability databases; the results above are tied to the tool and database versions recorded here. Static checks, mocked-provider tests, and local-container validation are not runtime IAM or cloud validation.
