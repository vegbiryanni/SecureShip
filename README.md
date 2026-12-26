# SecureShip

SecureShip is a reproducible DevSecOps pipeline example. Jenkins runs Terraform validation, mocked-provider Terraform tests, TFLint, Checkov IaC policy checks, and Trivy scans on unprivileged agents, then builds the image and records its digest and a CycloneDX SBOM. Only after all gates pass does a separate publisher agent receive the scanned image artifact, verify its digest, and publish an immutable commit-tagged container to Amazon ECR. Terraform creates the ECR repository and a least-privilege EC2 instance role for the dedicated publisher agent.

**Deployment status:** this project has not been deployed, and the Jenkinsfile has not been executed as a Jenkins build. No AWS account, Jenkins controller, agent, or credentials were supplied. On 2026-12-26, local validation passed: Terraform format, readonly initialization, validation, and 5 Terraform tests (36 assertions) passed; TFLint reported 0 issues; Checkov passed (33 passed / 0 failed / 0 skipped); the Trivy filesystem scan passed; the image built; the Trivy image scan passed with 0 HIGH/CRITICAL findings; a CycloneDX SBOM and image digest were produced; and the container smoke test passed. The Jenkinsfile passed the Jenkins 2.580.3 declarative linter, and all non-publishing shell stage blocks were executed locally through Git Bash; the ECR publish block was syntax-checked only. See [validation notes](docs/validation.md) for versions, exact results, and what remains unverified.

## Architecture

![SecureShip pipeline architecture](docs/architecture.svg)

```text
Git push / pull request
        |
        v
Jenkins on dedicated disposable agents (no static AWS keys)
        |
        +-- Preflight: Terraform version matches .terraform-version; tool versions
        +-- Terraform fmt / init -backend=false -lockfile=readonly / validate
        +-- Terraform test: mocked-provider tests for ECR, lifecycle, and IAM
        +-- TFLint: AWS ruleset lint
        +-- Checkov: Terraform checks; any failed check blocks the pipeline
        +-- Trivy filesystem: HIGH/CRITICAL vulnerability, misconfiguration, or secret blocks
        +-- Docker build
        +-- Trivy image: HIGH/CRITICAL vulnerability or misconfiguration blocks
        +-- Generate CycloneDX SBOM, record image digest and tag, archive artifacts
        +-- Publish only for trusted main (not a pull request): transfer image to the
            publisher agent, verify the loaded digest, and push the commit-SHA tag to ECR
```

The AWS integration publishes a scanned artifact to ECR. SecureShip does not provision a runtime service or claim to deploy a running application. A consumer can connect the image to an independently reviewed ECS/EKS deployment stage with separate deployment permissions.

## Repository contents

- `Jenkinsfile`: declarative pipeline with fail-closed gates, Terraform version assertion, readonly lockfile initialization, Terraform tests, TFLint, SBOM and digest artifacts, and trusted-`main`-only publishing.
- `app/`, `Dockerfile`, `nginx.conf`: minimal static sample service, non-root container on port 8080, health check, and explicitly versioned base image.
- `infra/`: ECR repository (immutable tags, scan-on-push, KMS encryption with the AWS-managed `aws/ecr` key, lifecycle retention), dedicated publisher EC2 instance profile / instance role, and pinned provider checksums in `.terraform.lock.hcl` (verified for `linux_amd64` and `windows_amd64`).
- `infra/tests/secureship.tftest.hcl`: mocked-provider Terraform tests for repository hardening, lifecycle retention, parameter validation, and IAM trust/permission statements.
- `.tflint.hcl`: TFLint configuration with the AWS ruleset pinned to 0.50.0.
- `docs/security-policy.md`: gate thresholds and exception policy.
- `docs/ci-threat-model.md`: CI trust boundaries, threats, mitigations, and residual risks.
- `docs/iam-policy.md`: permissions, trust assumptions, and agent hardening requirements.
- `docs/setup.md`: prerequisites, configuration, execution, cost/state notes, and cleanup.
- `docs/validation.md`: measured local results and unverified areas.
- `.terraform-version`: pinned Terraform CLI version (1.16.5).
- `.checkov.yaml`: explicit Terraform framework scan configuration.

## Security gates

| Stage | Gate |
| --- | --- |
| Preflight | Terraform version must exactly match `.terraform-version`; required tools must run. |
| Terraform validation | `terraform fmt -check -recursive`, init without a backend with `-lockfile=readonly`, `terraform validate`, and `terraform test` must all succeed. |
| TFLint | `tflint --init` and recursive lint with the pinned AWS ruleset must succeed with no issues. |
| Checkov | Terraform framework scan; any failed policy or scanner error fails the stage. No checks are skipped in project configuration. |
| Trivy filesystem | HIGH or CRITICAL vulnerabilities, misconfigurations, or secrets fail. |
| Trivy image | HIGH or CRITICAL vulnerabilities or misconfigurations fail. Unfixed findings are not exempted. |
| Artifacts | After the image scan passes, Jenkins generates a CycloneDX SBOM and records the image digest and tag as fingerprinted build artifacts. |
| Publish | Runs only after every gate and image build succeeds, only for branch `main`, and never for a change request. The publisher verifies the loaded image digest before pushing the source commit SHA tag. |

Thresholds are intentionally strict and may require remediation or a documented, time-limited policy change when upstream dependencies have findings. Do not lower thresholds silently or add blanket scanner suppressions. See [security policy](docs/security-policy.md) and the [CI threat model](docs/ci-threat-model.md).

## Quick start

Read [setup instructions](docs/setup.md) before provisioning. At minimum, install Terraform 1.16.5, TFLint, Checkov, Trivy, Docker, AWS CLI v2, and a Jenkins agent with those tools available. Install the Jenkins Pipeline, Timestamper, and Workspace Cleanup plugins. Configure the publisher agent with the Terraform-created EC2 instance profile and Jenkins with `AWS_REGION`, `AWS_ACCOUNT_ID`, and `ECR_REPOSITORY_URL` environment variables from Terraform outputs. Do not store AWS access keys in Jenkins credentials or the repository.

For local, no-AWS validation from this directory:

```sh
terraform -chdir=infra fmt -check -recursive
terraform -chdir=infra init -backend=false -input=false -lockfile=readonly
terraform -chdir=infra validate
terraform -chdir=infra test
tflint --init
tflint --recursive
checkov -d infra --framework terraform --config-file .checkov.yaml
trivy fs --scanners vuln,misconfig,secret --severity HIGH,CRITICAL --exit-code 1 --skip-dirs .git --skip-dirs infra/.terraform .
docker build -t secureship:local .
trivy image --scanners vuln,misconfig --severity HIGH,CRITICAL --exit-code 1 secureship:local
trivy image --format cyclonedx --output sbom.cdx.json secureship:local
```

These commands were run locally on 2026-12-26 with the results recorded in [validation notes](docs/validation.md). Static checks, mocked-provider tests, and a local container run cannot prove IAM runtime behavior, Jenkins agent isolation, registry availability, or a successful AWS push.

## Boundaries

- No AWS resources have been created by this deliverable.
- ECR charges for stored image data and requests; the instance role itself has no hourly cost, but the Jenkins EC2 agents do. The repository uses the AWS-managed `aws/ecr` key, not a customer-managed key; review current regional pricing before deployment. See [setup and operations](docs/setup.md#costs-state-and-cleanup).
- Terraform uses local state by default. For shared or production use, configure an encrypted, access-controlled remote backend with locking before applying. Keep state out of source control and restrict who can read it. Pipeline Terraform initialization uses `-backend=false` and never reads or writes remote state.
- The EC2 agent trust policy is for EC2. Attach the generated instance profile only to a dedicated, isolated agent. Never use this role on an internet-facing Jenkins controller or an agent that runs untrusted jobs.
- A Jenkinsfile cannot secure an unsafe Jenkins controller, plugin set, agent, or Docker daemon. Keep controllers and agents patched, restrict job configuration and credentials, use isolated ephemeral agents, configure branch-source trust so untrusted pull requests cannot replace the trusted Jenkinsfile or reach the publisher label, and protect `main` with reviewed changes. See the [CI threat model](docs/ci-threat-model.md).
- Image tags are immutable, and ECR lifecycle rules remove older images beyond the configured retention count. Promote by digest in downstream deployment workflows. This example does not sign images or produce a verifiable build-provenance attestation.
- The Terraform lock file contains checksums for `linux_amd64` and `windows_amd64`. Regenerate it with additional platforms if your Jenkins agents use a different architecture.

## License

MIT; see [LICENSE](LICENSE).
