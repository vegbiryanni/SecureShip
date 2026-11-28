output "ecr_repository_url" {
  description = "Set as ECR_REPOSITORY_URL in the Jenkins agent environment."
  value       = aws_ecr_repository.application.repository_url
}

output "ecr_repository_arn" {
  description = "ECR repository ARN."
  value       = aws_ecr_repository.application.arn
}

output "jenkins_agent_role_arn" {
  description = "Role ARN for review and attachment to a dedicated EC2 build agent."
  value       = aws_iam_role.jenkins_agent.arn
}

output "jenkins_agent_instance_profile_name" {
  description = "Attach this instance profile to the dedicated Jenkins EC2 build agent."
  value       = aws_iam_instance_profile.jenkins_agent.name
}

output "aws_account_id" {
  description = "Set as AWS_ACCOUNT_ID in Jenkins and verify against the agent identity."
  value       = data.aws_caller_identity.current.account_id
}
