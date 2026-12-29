# CI threat model

This document describes the trust assumptions and threats around the SecureShip pipeline. It complements the blocking gates in [security-policy.md](security-policy.md) and the IAM scope in [iam-policy.md](iam-policy.md). The pipeline is a reference implementation, not a certified secure supply chain.

## Assets and trust boundaries

- **Source and pipeline definition:** the protected `main` branch, reviewed changes, and the trusted `Jenkinsfile`.
- **Build workspace and artifacts:** the scanned image tar, image tag, image digest, CycloneDX SBOM, and scanner output. The Jenkins controller stores stashes and build artifacts.
- **Unprivileged build/scan agents:** Linux agents labelled `secureship-unprivileged` with Git, Terraform, TFLint, Checkov, Trivy, and Docker. They have no AWS credentials.
- **Publisher agent and role:** the Linux agent labelled `secureship-publisher`, its EC2 instance profile, and the Terraform-created IAM role. Only this role can obtain an ECR token and upload images to the project repository.
- **AWS account:** the ECR repository, IAM role/policy/instance profile, and operator credentials used for Terraform provisioning.
- **Jenkins controller and plugins:** the controller, its configuration, credentials, and installed plugins.

Trust boundaries run between contributors and `main`, between the controller and agents, between unprivileged agents and the publisher agent, and between Jenkins and the AWS account. A compromised controller or an untrusted Jenkinsfile sits above every other control in this repository.

## Threats and mitigations

| Threat | Mitigation in this repository | Residual risk and operator action |
| --- | --- | --- |
| An untrusted pull request changes the Jenkinsfile or selects the publisher label. | Publish runs only when the branch is `main` and the build is not a change request (`beforeAgent true`, `allOf { branch 'main'; not { changeRequest() } }`). Documentation requires branch-source trust so untrusted pull requests use the trusted Jenkinsfile. Build/scan agents have no AWS role. | Jenkins configuration is outside the repository. Protect `main`, require reviews, restrict who can change job definitions, and configure branch-source trust correctly. |
| A compromised build/scan agent or Docker daemon tampers with the image after scanning. | The scanned image is saved only after the image scan passes; the tag, image digest, and SBOM are generated in the same stage. The publisher verifies the loaded image digest against `image-digest.txt` before pushing. Publishing uses a separate agent. | The build agent can still build a malicious image that passes scanners. There is no image signature, reproducible build, or verifiable provenance attestation in this example. |
| Artifacts are altered in the Jenkins stash or workspace before publishing. | `image-digest.txt` travels with the image and is checked after `docker load`; artifacts are archived and fingerprinted in Jenkins. | The controller and stash storage are trusted. An attacker with controller access can alter the image and digest together. Use access control and retention policies on Jenkins. |
| The controller or a plugin is compromised. | The controller is kept separate from all Docker-capable agents; only the publisher agent has AWS credentials. Plugins and tools should be pinned and updated deliberately. | Controller compromise can change pipeline logic, steal artifacts, or schedule work on the publisher agent. Patch Jenkins, minimize plugins, and restrict administrative access. |
| The publisher agent is reachable or runs untrusted workloads. | The role trusts only `ec2.amazonaws.com`; the workflow expects a dedicated disposable EC2 agent with the instance profile. The role grants only `ecr:GetAuthorizationToken` plus five upload actions scoped to the repository ARN. | Anyone who can launch or modify EC2 instances, attach the role, or alter the trusted `main` pipeline can publish. Restrict EC2/IAM permissions, isolate the agent, and do not share its Docker daemon with untrusted jobs. |
| The publisher agent tries to push to a different account or region. | The publish script requires `AWS_REGION`, `AWS_ACCOUNT_ID`, and `ECR_REPOSITORY_URL`, checks the URL account/region pattern, and compares `aws sts get-caller-identity` with `AWS_ACCOUNT_ID`. | A compromised publisher role can still push images to this repository with new tags. ECR immutability prevents replacing an existing commit tag, and `force_delete = false` prevents accidental repository deletion. |
| Long-lived AWS keys leak from Jenkins. | Build and scan agents receive no AWS credentials; the publisher uses the EC2 instance profile. Documentation forbids storing access keys in Jenkins or the repository. | The AWS operator identity used for Terraform apply remains a separate privileged credential. Protect it and review plans before applying. |
| Scanner or plugin supply-chain compromise. | Names, versions, and base images are pinned where practical; TFLint, Checkov, and Trivy versions are reported in Preflight; Terraform provider versions and checksums are locked. The pipeline fails closed on scanner errors. | TFLint downloads the AWS ruleset plugin, Terraform downloads the pinned provider, and scanners update policy/vulnerability data from the network. Pin agent images, control outbound access, and treat scanner updates as reviewed changes. The Nginx base image is tag-pinned but not digest-pinned. |
| Sensitive data appears in source or artifacts. | Trivy filesystem scanning includes secret detection; no credentials or state files are committed. `.gitignore` excludes state, tfvars, plan files, and generated pipeline artifacts. | Keep SBOMs, scanner logs, Jenkins artifacts, and Terraform state in access-controlled stores according to retention policy. |

## Assumptions

- The Jenkins controller, its administrators, and the trusted `main` branch are not hostile.
- AWS account administrators, Terraform operators, and EC2/IAM administrators are trusted principals.
- GitHub branch protection and Jenkins branch-source trust are configured as described in [setup.md](setup.md).
- The pipeline ends at ECR. Downstream release systems handle workload deployment, image signing, admission controls and runtime protection.

## Review triggers

Revisit this threat model before adding agents, changing agent labels, sharing a Docker daemon, adding AWS permissions, introducing a deployment stage, moving to a remote Terraform backend, or changing the trusted branch/pull-request model.
