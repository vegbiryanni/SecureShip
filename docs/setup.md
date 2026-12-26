# Setup and operations

## Prerequisites

- A dedicated AWS sandbox/account and an approved budget.
- Terraform CLI 1.16.5, AWS CLI v2, TFLint, Checkov, Trivy, Docker Engine, and Git.
- A Jenkins controller with the Pipeline, Timestamper, and Workspace Cleanup plugins, unprivileged Linux build/scan agents with Git, Terraform 1.16.5, TFLint, Checkov, Trivy, and Docker CLI/daemon, and a dedicated Linux publisher agent with Git, Docker CLI/daemon, and AWS CLI v2. Keep the controller separate from all Docker-capable agents. Only the publisher EC2 agent receives the Terraform-created instance profile.
- An AWS operator identity with permission to create the listed ECR, IAM role, policy, and instance profile resources. Jenkins does not provision infrastructure.
- Outbound network access from build/scan agents for Terraform provider verification, TFLint AWS ruleset installation, and scanner policy/vulnerability database updates, or approved pre-populated caches.

The repository does not configure a Jenkins controller, install plugins, create an EC2 host, or manage Jenkins credentials. Use approved, pinned agent images or configuration management for agent dependencies.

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

These are instructions, not evidence of deployment or authorization to apply. Provide the resulting `ecr_repository_url`, `aws_account_id`, and instance profile name to the Jenkins administrator. Attach the instance profile only to the dedicated EC2 build agent.

## Configure Jenkins

Create a multibranch pipeline for this repository with a webhook or polling trigger and a protected `main` branch. Configure branch-source trust so untrusted pull requests use the Jenkinsfile from the target branch and cannot run code on the publisher agent. Set these environment variables on the publisher agent/job:

- `AWS_REGION`: Terraform deployment region.
- `AWS_ACCOUNT_ID`: `terraform output -raw aws_account_id`.
- `ECR_REPOSITORY_URL`: `terraform output -raw ecr_repository_url`.

AWS CLI on the publisher agent must obtain short-lived credentials from the attached instance profile. Verify `aws sts get-caller-identity` on that agent and ensure the expected account matches. Do not configure access keys as Jenkins credentials. Pull-request jobs run Terraform and security stages on unprivileged agents without the SecureShip publishing role. Publish only runs for branch `main` and is explicitly disabled for change requests; before pushing, the publisher verifies that the loaded image digest matches the scanned build artifact's digest. Only trusted `main` builds run the ECR publish stage.

After a successful image build and scan, Jenkins archives `sbom.cdx.json`, `image-tag.txt`, and `image-digest.txt` as fingerprinted build artifacts. Configure access control and retention for Jenkins artifacts, scanner logs, and build records according to your organization's policy.

Configure required Jenkins status checks and review protection for `main`. A green pipeline means configured stages passed for that commit; it does not constitute a compliance certification or guarantee the absence of vulnerabilities.

## Validate without AWS changes

From project root:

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

`terraform init -backend=false` does not contact AWS or create resources, but may contact the Terraform provider registry to download the pinned provider. `terraform test` uses a mocked AWS provider and requires no AWS credentials. `tflint --init` installs the pinned AWS ruleset plugin. Do not run `terraform apply` on a local validation pass. See [validation.md](validation.md) for the measured local results and unverified areas.

## Costs, state, and cleanup

### Costs

No AWS resources are created by this validation workflow. When provisioned, the resources in this example can incur charges:

- **ECR:** storage for retained images and request charges. The lifecycle policy deletes images beyond `image_retention_count` (default 20). The repository uses the AWS-managed `aws/ecr` KMS key rather than a customer-managed key.
- **EC2 publisher agent:** the Terraform code creates only an IAM role, policy, and instance profile. Any EC2 host you attach it to (and its EBS volumes, public IPv4 address, or data transfer) is billed separately and is outside this repository.
- **Other services:** no VPC, NAT gateway, load balancer, ECS/EKS cluster, or runtime compute is created by this example. Describe the plan in the target region and review current AWS pricing before applying.

### Remote state

The example defaults to local state, which may contain resource identifiers and outputs. For shared or production use, configure an encrypted remote backend with locking and access controls before applying. Keep state and plan files out of source control; `.gitignore` excludes common state and plan filenames. Restrict who can read state and who can run Terraform apply. Do not give the build agent Terraform apply permissions.

### Cleanup

First disable publishing jobs and confirm no consumer depends on the ECR images. Terraform destroy will fail while the immutable repository contains images because `force_delete` is false. Review retention and artifact retention needs, then remove repository images only under your organization's approved change process. Re-run a reviewed destroy plan and apply to remove the repository, instance profile, policy, and role. Terminate the EC2 agent separately if you created it; this example does not provision or clean up Jenkins compute. Preserve state and logs per retention requirements.
