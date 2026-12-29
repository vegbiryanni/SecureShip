# Setup and operations

## Prerequisites

- A dedicated AWS sandbox/account and an approved budget.
- Terraform CLI 1.16.5, AWS CLI v2, TFLint, Checkov, Trivy, Docker Engine, and Git.
- A Jenkins controller with the Pipeline, Timestamper, and Workspace Cleanup plugins, unprivileged Linux build/scan agents with Git, Terraform 1.16.5, TFLint, Checkov, Trivy, and Docker CLI/daemon, and a dedicated Linux publisher agent with Git, Docker CLI/daemon, and AWS CLI v2. Keep the controller separate from all Docker-capable agents. Only the publisher EC2 agent receives the Terraform-created instance profile.
- An AWS operator identity with permission to provision the ECR repository, IAM role, policy and instance profile through Terraform.
- Outbound network access from build/scan agents for Terraform provider verification, TFLint AWS ruleset installation, and scanner policy/vulnerability database updates, or approved pre-populated caches.

Manage the Jenkins controller, plugins, EC2 host and credentials separately. Use approved, pinned agent images or configuration management for agent dependencies.

Preflight fails if the Terraform CLI version differs from `.terraform-version` (1.16.5) or if a required tool is missing. The Terraform stage uses `-lockfile=readonly`; the committed `.terraform.lock.hcl` has been verified for `linux_amd64` and `windows_amd64`. If your agents use another platform (for example `linux_arm64`), update the lock file with that platform's checksums in a reviewed change.

## Provision ECR and the build role

From the project root, first inspect account and region context and review costs and IAM changes. Configure `infra/terraform.tfvars` from the example if needed; that file is ignored by Git. Use a secured remote state backend for shared/team use. The example intentionally has no backend configuration and will use local state. Pipeline Terraform initialization uses `-backend=false`, so CI never reads or writes the operator's state.

```sh
cd infra
terraform init
terraform fmt -check -recursive
terraform validate
terraform plan -out=secureship.tfplan
terraform show secureship.tfplan
```

Apply only after reviewing the plan and confirming the target account, region, permissions, and budget:

```sh
terraform apply secureship.tfplan
terraform output
```

Give the Jenkins administrator the `ecr_repository_url`, `aws_account_id` and instance profile name. Attach the profile only to the dedicated EC2 publisher agent.

## Configure Jenkins

Create a multibranch pipeline for this repository with a webhook or polling trigger and a protected `main` branch. Configure branch-source trust so untrusted pull requests use the Jenkinsfile from the target branch and cannot run code on the publisher agent. Set these environment variables on the publisher agent/job:

- `AWS_REGION`: Terraform deployment region.
- `AWS_ACCOUNT_ID`: `terraform output -raw aws_account_id`.
- `ECR_REPOSITORY_URL`: `terraform output -raw ecr_repository_url`.

AWS CLI on the publisher agent must obtain short-lived credentials from the attached instance profile. Verify `aws sts get-caller-identity` on that agent and ensure the expected account matches. Do not configure access keys as Jenkins credentials. Pull-request jobs run Terraform and security stages on unprivileged agents without the SecureShip publishing role. Publish only runs for branch `main` and is explicitly disabled for change requests; before pushing, the publisher verifies that the loaded image digest matches the scanned build artifact's digest. Only trusted `main` builds run the ECR publish stage.

After a successful image build and scan, Jenkins archives `sbom.cdx.json`, `image-tag.txt`, and `image-digest.txt` as fingerprinted build artifacts. Configure access control and retention for Jenkins artifacts, scanner logs, and build records according to your organization's policy.

Configure required Jenkins status checks and review protection for `main`. A green pipeline means configured stages passed for that commit; it does not constitute a compliance certification or guarantee the absence of vulnerabilities.

## Run the configuration and image checks

Run these commands from the project root.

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

Terraform initialization uses the pinned provider version. The tests check repository settings, retention, input validation and IAM permissions. `tflint --init` installs the pinned AWS ruleset. See the [validation record](validation.md) for commands, versions and results.

## Costs, state, and cleanup

### Costs

Review regional pricing for the following items before applying the plan.

- **ECR:** storage for retained images and request charges. The lifecycle policy deletes images beyond `image_retention_count` (default 20). The repository uses the AWS-managed `aws/ecr` KMS key rather than a customer-managed key.
- **EC2 publisher agent:** the Terraform code creates only an IAM role, policy, and instance profile. Any EC2 host you attach it to (and its EBS volumes, public IPv4 address, or data transfer) is billed separately and is outside this repository.
- **Supporting infrastructure** — Budget separately for networking, load balancing and application hosting.

### Remote state

The example defaults to local state, which may contain resource identifiers and outputs. For shared or production use, configure an encrypted remote backend with locking and access controls before applying. Keep state and plan files out of source control; `.gitignore` excludes common state and plan filenames. Restrict who can read state and who can run Terraform apply. Do not give the build agent Terraform apply permissions.

### Cleanup

Disable publishing jobs and confirm that consumers no longer depend on the images. With `force_delete = false`, Terraform requires an empty ECR repository. Follow your retention policy and approved change process to remove images. Review the destroy plan before removing the repository, instance profile, policy and role. Manage the EC2 agent lifecycle separately and preserve state and logs according to your retention policy.
