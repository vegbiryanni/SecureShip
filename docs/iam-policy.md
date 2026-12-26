# IAM design and scope

Terraform creates one EC2-assumable role, one instance profile, and one inline policy for the dedicated publisher agent. Build and scan agents do not need AWS credentials.

## Trust

The role trusts the `ec2.amazonaws.com` service principal with a single `sts:AssumeRole` statement. Attach its instance profile only to a dedicated Jenkins build agent. The policy does not trust Jenkins users or arbitrary AWS accounts directly. Control who can launch or modify the agent and who can pass the role. A role with this trust must not be attached to a public Jenkins controller.

## Permissions

`ecr:GetAuthorizationToken` uses resource `*` because ECR requires a wildcard resource for that action. The upload actions (`BatchCheckLayerAvailability`, `CompleteLayerUpload`, `InitiateLayerUpload`, `PutImage`, `UploadLayerPart`) are scoped to the single SecureShip ECR repository ARN. No ECR read, delete, repository administration, IAM, EC2, or ECS permissions are granted to the agent role.

Terraform provisioning uses the operator's existing AWS identity and is not granted to Jenkins. The operator must separately authorize the resources/actions in the Terraform plan; do not give the build agent Terraform apply permissions.

## Validation

The mocked-provider tests in `infra/tests/secureship.tftest.hcl` assert that:

- the trust policy has exactly one statement, allows only `sts:AssumeRole`, and names only the `ec2.amazonaws.com` service principal;
- the ECR authentication statement allows only `ecr:GetAuthorizationToken` on `*`;
- the publish statement allows only the five image upload actions and targets only the SecureShip repository ARN;
- the role, inline policy, and instance profile are wired together with the expected names and one-hour maximum session duration.

Checkov and TFLint run as separate pipeline gates. The tests use a mocked provider and do not prove runtime IAM behavior or AWS authorization; review plans and test in a sandbox account before relying on the policy.

## Build trust boundary

Anyone able to change a trusted Jenkinsfile or run a trusted `main` build can cause image publishing under this role. Require reviewed changes, protect the branch, prevent untrusted pull requests from using the privileged agent, and isolate the Docker daemon. Jenkins administrators and EC2 administrators remain trusted principals. This role alone cannot safely compensate for an untrusted controller or build definition. See [ci-threat-model.md](ci-threat-model.md).
