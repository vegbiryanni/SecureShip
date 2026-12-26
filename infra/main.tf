data "aws_caller_identity" "current" {}

resource "aws_ecr_repository" "application" {
  name                 = "${var.name_prefix}-application"
  image_tag_mutability = "IMMUTABLE"
  force_delete         = false

  image_scanning_configuration {
    scan_on_push = true
  }

  # KMS encryption with the AWS-managed aws/ecr key (no kms_key specified): no monthly
  # customer-managed-key fee, and push/pull callers need no extra KMS IAM permissions.
  encryption_configuration {
    encryption_type = "KMS"
  }

  tags = {
    Name = "${var.name_prefix}-application"
  }
}

resource "aws_ecr_lifecycle_policy" "application" {
  repository = aws_ecr_repository.application.name

  policy = jsonencode({
    rules = [{
      rulePriority = 1
      description  = "Expire older images beyond the configured retention count"
      selection = {
        tagStatus   = "any"
        countType   = "imageCountMoreThan"
        countNumber = var.image_retention_count
      }
      action = { type = "expire" }
    }]
  })
}

data "aws_iam_policy_document" "agent_trust" {
  statement {
    sid     = "AllowDedicatedEC2BuildAgent"
    effect  = "Allow"
    actions = ["sts:AssumeRole"]

    principals {
      type        = "Service"
      identifiers = ["ec2.amazonaws.com"]
    }
  }
}

resource "aws_iam_role" "jenkins_agent" {
  name                 = "${var.name_prefix}-jenkins-agent"
  assume_role_policy   = data.aws_iam_policy_document.agent_trust.json
  max_session_duration = 3600

  tags = {
    Name = "${var.name_prefix}-jenkins-agent"
  }
}

data "aws_iam_policy_document" "ecr_publish" {
  statement {
    sid       = "AuthenticateToECR"
    effect    = "Allow"
    actions   = ["ecr:GetAuthorizationToken"]
    resources = ["*"]
  }

  statement {
    sid    = "PublishToProjectRepository"
    effect = "Allow"
    actions = [
      "ecr:BatchCheckLayerAvailability",
      "ecr:CompleteLayerUpload",
      "ecr:InitiateLayerUpload",
      "ecr:PutImage",
      "ecr:UploadLayerPart",
    ]
    resources = [aws_ecr_repository.application.arn]
  }
}

resource "aws_iam_role_policy" "ecr_publish" {
  name   = "${var.name_prefix}-ecr-publish"
  role   = aws_iam_role.jenkins_agent.id
  policy = data.aws_iam_policy_document.ecr_publish.json
}

resource "aws_iam_instance_profile" "jenkins_agent" {
  name = "${var.name_prefix}-jenkins-agent"
  role = aws_iam_role.jenkins_agent.name
}
