# Validation record

## Authoring status

Terraform 1.16.5 formatting passed. Provider initialization completed and generated `infra/.terraform.lock.hcl` for AWS provider 6.74.0. Terraform schema validation passed when run with approved execution; the restricted run could not complete the provider schema handshake. The lock file contains registry package checksums, but the explicit Linux checksum refresh was not confirmed. Docker CLI 29.7.2 is present, but its daemon is unavailable. Checkov, Trivy, and Jenkins CLIs are not installed. No successful scanner run, container build, Jenkins run, AWS plan, or AWS deployment is claimed.

Run the commands in [setup](setup.md) using the pinned tool versions and record actual tool versions, command outcomes, date, and any findings here before presenting validation as complete. Checkov and Trivy use network-fed databases/policies, so record scan timestamps and database versions when available. A static pass is not runtime IAM or cloud validation.

## Pending verification

- Linux Jenkins agent validation and cross-platform provider lock checksum review.
- Checkov results against the selected pinned AWS provider.
- Trivy filesystem and built-image results against current vulnerability databases.
- Jenkins declarative pipeline syntax and execution on the configured agent.
- IAM role attachment, ECR authentication, and an authorized test push in a sandbox AWS account.
