mock_provider "aws" {
  mock_data "aws_caller_identity" {
    defaults = {
      account_id = "123456789012"
      arn        = "arn:aws:iam::123456789012:user/test"
      user_id    = "AIDAEXAMPLE"
    }
  }

  mock_data "aws_iam_policy_document" {
    defaults = {
      json = "{\"Version\":\"2012-10-17\",\"Statement\":[]}"
    }
  }
}

run "defaults_create_hardened_repository_and_publisher_role" {
  command = apply

  assert {
    condition     = aws_ecr_repository.application.name == "secureship-application"
    error_message = "ECR repository name must use the default name_prefix."
  }

  assert {
    condition     = aws_ecr_repository.application.image_tag_mutability == "IMMUTABLE"
    error_message = "ECR repository must use immutable image tags."
  }

  assert {
    condition     = aws_ecr_repository.application.force_delete == false
    error_message = "ECR repository must not allow force deletion."
  }

  assert {
    condition     = aws_ecr_repository.application.image_scanning_configuration[0].scan_on_push == true
    error_message = "ECR repository must scan images on push."
  }

  assert {
    condition     = aws_ecr_repository.application.encryption_configuration[0].encryption_type == "KMS"
    error_message = "ECR repository must use KMS encryption."
  }

  assert {
    condition     = length(jsondecode(aws_ecr_lifecycle_policy.application.policy).rules) == 1
    error_message = "ECR lifecycle policy must contain exactly one rule."
  }

  assert {
    condition     = jsondecode(aws_ecr_lifecycle_policy.application.policy).rules[0].selection.countNumber == 20
    error_message = "ECR lifecycle policy must retain 20 images by default."
  }

  assert {
    condition     = jsondecode(aws_ecr_lifecycle_policy.application.policy).rules[0].selection.tagStatus == "any"
    error_message = "ECR lifecycle rule must apply to all tags."
  }

  assert {
    condition     = jsondecode(aws_ecr_lifecycle_policy.application.policy).rules[0].selection.countType == "imageCountMoreThan"
    error_message = "ECR lifecycle rule must use imageCountMoreThan."
  }

  assert {
    condition     = jsondecode(aws_ecr_lifecycle_policy.application.policy).rules[0].action.type == "expire"
    error_message = "ECR lifecycle rule must expire old images."
  }

  assert {
    condition     = jsondecode(aws_ecr_lifecycle_policy.application.policy).rules[0].rulePriority == 1
    error_message = "ECR lifecycle rule must have priority 1."
  }

  assert {
    condition     = aws_ecr_lifecycle_policy.application.repository == aws_ecr_repository.application.name
    error_message = "ECR lifecycle policy must target the ECR repository."
  }

  assert {
    condition     = aws_iam_role.jenkins_agent.name == "secureship-jenkins-agent"
    error_message = "Publisher IAM role name must use the default name_prefix."
  }

  assert {
    condition     = aws_iam_role.jenkins_agent.max_session_duration == 3600
    error_message = "Publisher IAM role session duration must be one hour."
  }

  assert {
    condition     = aws_iam_role_policy.ecr_publish.name == "secureship-ecr-publish"
    error_message = "Publisher inline policy name must use the default name_prefix."
  }

  assert {
    condition     = aws_iam_role_policy.ecr_publish.role == aws_iam_role.jenkins_agent.id
    error_message = "Publisher inline policy must attach to the publisher role."
  }

  assert {
    condition     = aws_iam_instance_profile.jenkins_agent.role == aws_iam_role.jenkins_agent.name
    error_message = "Publisher instance profile must reference the publisher role."
  }

  assert {
    condition     = output.aws_account_id == "123456789012"
    error_message = "Account ID output must come from the current caller identity."
  }

  assert {
    condition     = output.ecr_repository_url == aws_ecr_repository.application.repository_url
    error_message = "ECR repository URL output must come from the repository."
  }
}

run "custom_prefix_and_retention_are_applied" {
  command = plan

  variables {
    name_prefix           = "demo-app"
    image_retention_count = 37
  }

  assert {
    condition     = aws_ecr_repository.application.name == "demo-app-application"
    error_message = "ECR repository name must use the configured name_prefix."
  }

  assert {
    condition     = aws_ecr_lifecycle_policy.application.repository == "demo-app-application"
    error_message = "ECR lifecycle policy must target the configured repository."
  }

  assert {
    condition     = jsondecode(aws_ecr_lifecycle_policy.application.policy).rules[0].selection.countNumber == 37
    error_message = "ECR lifecycle policy must use the configured retention count."
  }

  assert {
    condition     = aws_iam_role.jenkins_agent.name == "demo-app-jenkins-agent"
    error_message = "Publisher IAM role name must use the configured name_prefix."
  }

  assert {
    condition     = aws_iam_role_policy.ecr_publish.name == "demo-app-ecr-publish"
    error_message = "Publisher inline policy name must use the configured name_prefix."
  }

  assert {
    condition     = aws_iam_instance_profile.jenkins_agent.name == "demo-app-jenkins-agent"
    error_message = "Publisher instance profile name must use the configured name_prefix."
  }
}

run "iam_policy_statements_are_scoped" {
  command = apply

  assert {
    condition     = length(data.aws_iam_policy_document.agent_trust.statement) == 1
    error_message = "Publisher trust policy must contain exactly one statement."
  }

  assert {
    condition     = data.aws_iam_policy_document.agent_trust.statement[0].effect == "Allow"
    error_message = "Publisher trust policy statement must allow its principal."
  }

  assert {
    condition     = toset(data.aws_iam_policy_document.agent_trust.statement[0].actions) == toset(["sts:AssumeRole"])
    error_message = "Publisher trust policy must only allow sts:AssumeRole."
  }

  assert {
    condition     = [for principal in data.aws_iam_policy_document.agent_trust.statement[0].principals : "${principal.type}:${join(",", principal.identifiers)}"] == ["Service:ec2.amazonaws.com"]
    error_message = "Publisher trust policy must only trust the EC2 service principal."
  }

  assert {
    condition     = length(data.aws_iam_policy_document.ecr_publish.statement) == 2
    error_message = "Publisher permissions policy must contain exactly two statements."
  }

  assert {
    condition     = data.aws_iam_policy_document.ecr_publish.statement[0].sid == "AuthenticateToECR"
    error_message = "ECR authentication statement SID must remain stable."
  }

  assert {
    condition     = toset(data.aws_iam_policy_document.ecr_publish.statement[0].actions) == toset(["ecr:GetAuthorizationToken"])
    error_message = "ECR authentication statement must only allow GetAuthorizationToken."
  }

  assert {
    condition     = toset(data.aws_iam_policy_document.ecr_publish.statement[0].resources) == toset(["*"])
    error_message = "ECR GetAuthorizationToken must use the wildcard resource."
  }

  assert {
    condition     = data.aws_iam_policy_document.ecr_publish.statement[1].sid == "PublishToProjectRepository"
    error_message = "ECR publish statement SID must remain stable."
  }

  assert {
    condition     = toset(data.aws_iam_policy_document.ecr_publish.statement[1].actions) == toset(["ecr:BatchCheckLayerAvailability", "ecr:CompleteLayerUpload", "ecr:InitiateLayerUpload", "ecr:PutImage", "ecr:UploadLayerPart"])
    error_message = "ECR publish statement must only grant the five image upload actions."
  }

  assert {
    condition     = toset(data.aws_iam_policy_document.ecr_publish.statement[1].resources) == toset([aws_ecr_repository.application.arn])
    error_message = "ECR publish statement must only target the SecureShip repository."
  }
}

run "invalid_name_prefix_is_rejected" {
  command = plan

  variables {
    name_prefix = "Not_Valid"
  }

  expect_failures = [var.name_prefix]
}

run "invalid_retention_count_is_rejected" {
  command = plan

  variables {
    image_retention_count = 4
  }

  expect_failures = [var.image_retention_count]
}
