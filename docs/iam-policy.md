# IAM design and scope

Terraform creates one EC2-assumable role, one instance profile, and one inline policy for the dedicated publisher agent. Build and scan agents do not need AWS credentials.

## Trust

The role trusts the `ec2.amazonaws.com` service principal. Attach its instance profile only to a dedicated Jenkins build agent. The policy does not trust Jenkins users or arbitrary AWS accounts directly. Control who can launch or modify the agent and who can pass the role. A role with this trust must not be attached to a public Jenkins controller.

## Permissions

`ecr:GetAuthorizationToken` uses resource `*` because ECR requires a wildcard resource for that action. The upload actions (`BatchCheckLayerAvailability`, `CompleteLayerUpload`, `InitiateLayerUpload`, `PutImage`, `UploadLayerPart`) are scoped to the single SecureShip ECR repository ARN. No ECR read, delete, repository administration, IAM, EC2, or ECS permissions are granted to the agent role.

Terraform provisioning uses the operator's existing AWS identity and is not granted to Jenkins. The operator must separately authorize the resources/actions in the Terraform plan; do not give the build agent Terraform apply permissions.

## Build trust boundary

Anyone able to change a trusted Jenkinsfile or run a trusted `main` build can cause image publishing under this role. Require reviewed changes, protect the branch, prevent untrusted pull requests from using the privileged agent, and isolate the Docker daemon. Jenkins administrators and EC2 administrators remain trusted principals. This role alone cannot safely compensate for an untrusted controller or build definition.
