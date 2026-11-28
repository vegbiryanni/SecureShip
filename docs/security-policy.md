# SecureShip security policy

## Blocking thresholds

- Terraform format, initialization, or validation errors block the run.
- Checkov scans the Terraform directory with the Terraform framework. Failed checks and scanner errors block the run. The repository configuration disables external module downloads and does not define skipped checks.
- Trivy filesystem scan includes vulnerability, misconfiguration, and secret scanners. HIGH and CRITICAL results fail the run. Trivy's nonzero exit on scanner errors also fails the run.
- Trivy image scan includes vulnerability and misconfiguration scanners. HIGH and CRITICAL results fail the run.
- The image is pushed only after all prior stages pass, and only from `main`.

## Exceptions

Do not suppress findings globally, use `--ignore-unfixed`, or set scanner soft-fail flags. For an exception, record the finding identifier, affected file or package, risk rationale, compensating control, owner, approver, and expiry date in a reviewed change. Prefer a narrow scanner-supported exception with a test and expiry. Re-run the same gates after remediation or exception approval. No exceptions are configured in this example.

## Pipeline and agent controls

- Protect `main` with required reviews and required Jenkins status checks.
- Do not let untrusted pull requests execute on an agent with AWS privileges. Use separate unprivileged build/scan agents and a publisher agent with the instance profile. Configure Jenkins branch-source trust so pull requests cannot replace the trusted Jenkinsfile or select the publisher label. Only a trusted protected-branch job receives the publishing instance profile.
- Use a dedicated disposable EC2 agent, patch it, restrict inbound access, and avoid sharing its Docker daemon with untrusted workloads. The role only grants ECR token retrieval and image upload actions to this project's repository.
- Do not use long-lived AWS access keys. The agent obtains temporary credentials through its EC2 instance profile.
- Preserve scanner output and build provenance in the CI system's access-controlled retention store according to your organization's retention policy.
- Pin and update scanner and build tools deliberately; review upstream release notes and rerun scans when updating versions.

## Image policy

The sample uses an explicit Nginx Alpine image tag, runs as the unprivileged `nginx` user, and exposes only its application port. ECR tags are immutable, and the pipeline publishes only a full source commit SHA. The lifecycle policy retains the most recent configured count across tags. Downstream systems should deploy by immutable image digest and verify provenance independently.
