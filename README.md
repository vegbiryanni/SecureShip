# SecureShip

SecureShip is a reproducible DevSecOps pipeline example. Jenkins runs Terraform validation and Checkov IaC policy checks, scans the filesystem and built image with Trivy on unprivileged agents, then transfers the scanned image artifact to a separate publisher agent. That agent publishes an immutable commit-tagged container to Amazon ECR only when all gates pass. Terraform creates the ECR repository and a least-privilege EC2 instance role for the dedicated publisher agent.

**Deployment status:** this project has not been deployed. No AWS account, Jenkins controller, agent, credentials, or scan results were supplied. The workflow and configuration are implementation artifacts; run the documented validation and deployment steps in an account you control before describing them as operational.

## Architecture

![SecureShip pipeline architecture](docs/architecture.svg)

```text
Git push / pull request
        |
        v
Jenkins on dedicated disposable agents (no static AWS keys)
        |
        +-- Terraform fmt / init -backend=false / validate
        +-- Checkov: Terraform checks; any failed check blocks the pipeline
        +-- Trivy filesystem: HIGH/CRITICAL vulnerability, misconfiguration, or secret blocks
        +-- Docker build
        +-- Trivy image: HIGH/CRITICAL vulnerability or misconfiguration blocks
        +-- On main only: transfer scanned image to publisher agent and push commit-SHA tag to ECR
```

The AWS integration publishes a scanned artifact to ECR. SecureShip does not provision a runtime service or claim to deploy a running application. A consumer can connect the image to an independently reviewed ECS/EKS deployment stage with separate deployment permissions.

## Repository contents

- `Jenkinsfile`: declarative pipeline with fail-closed gates and main-branch-only publishing.
- `app/`, `Dockerfile`, `nginx.conf`: minimal static sample service, non-root container on port 8080, health check, and explicitly versioned base image.
- `infra/`: ECR repository, dedicated publisher EC2 instance profile / instance role, and pinned provider checksums in `.terraform.lock.hcl`.
- `docs/security-policy.md`: gate thresholds and exception policy.
- `docs/iam-policy.md`: permissions, trust assumptions, and agent hardening requirements.
- `docs/setup.md`: prerequisites, configuration, execution, and cleanup.
- `.terraform-version`: pinned Terraform CLI version (1.16.5).
- `.checkov.yaml`: explicit Terraform framework scan configuration.

## Security gates

| Stage | Gate |
| --- | --- |
| Terraform | `terraform fmt -check -recursive`, init without a backend, and `terraform validate` must all succeed. |
| Checkov | Terraform framework scan; any failed policy or scanner error fails the stage. No checks are skipped in project configuration. |
| Trivy filesystem | HIGH or CRITICAL vulnerabilities, misconfigurations, or secrets fail. |
| Trivy image | HIGH or CRITICAL vulnerabilities or misconfigurations fail. Unfixed findings are not exempted. |
| Publish | Runs only after every gate and image build succeeds, and only for branch `main`; the image tag is the source commit SHA. |

Thresholds are intentionally strict and may require remediation or a documented, time-limited policy change when upstream dependencies have findings. Do not lower thresholds silently or add blanket scanner suppressions. See [security policy](docs/security-policy.md).

## Quick start

Read [setup instructions](docs/setup.md) before provisioning. At minimum, install Terraform 1.16.5, Checkov, Trivy, Docker, AWS CLI v2, and a Jenkins agent with those tools available. Configure the agent with the Terraform-created EC2 instance profile and Jenkins with `AWS_REGION`, `AWS_ACCOUNT_ID`, and `ECR_REPOSITORY_URL` environment variables from Terraform outputs. Do not store AWS access keys in Jenkins credentials or the repository.

For local, no-AWS validation from this directory:

```sh
terraform -chdir=infra fmt -check -recursive
terraform -chdir=infra init -backend=false -input=false
terraform -chdir=infra validate
checkov -d infra --framework terraform --config-file .checkov.yaml
trivy fs --scanners vuln,misconfig,secret --severity HIGH,CRITICAL --exit-code 1 --skip-dirs .git --skip-dirs infra/.terraform .
docker build -t secureship:local .
trivy image --scanners vuln,misconfig --severity HIGH,CRITICAL --exit-code 1 secureship:local
```

These commands were not run in the authoring environment unless recorded in [validation notes](docs/validation.md). Static checks cannot prove IAM runtime behavior, registry availability, or a successful AWS push.

## Boundaries

- No AWS resources have been created by this deliverable.
- ECR charges for stored image data and requests; the instance role itself has no hourly cost, but the Jenkins EC2 agent does. Review regional pricing before deployment.
- Terraform uses local state by default. For shared or production use, configure an encrypted, access-controlled remote backend with locking before applying. Keep state out of source control.
- The EC2 agent trust policy is for EC2. Attach the generated instance profile only to a dedicated, isolated agent. Never use this role on an internet-facing Jenkins controller or an agent that runs untrusted jobs.
- A Jenkinsfile cannot secure an unsafe Jenkins controller, plugin set, agent, or Docker daemon. Keep controllers and agents patched, restrict job configuration and credentials, use isolated ephemeral agents, configure branch-source trust so untrusted pull requests cannot replace the trusted Jenkinsfile or reach the publisher label, and protect `main` with reviewed changes.
- Image tags are immutable, and ECR lifecycle rules remove older images beyond the configured retention count. Promote by digest in downstream deployment workflows.

## License

MIT; see [LICENSE](LICENSE).
