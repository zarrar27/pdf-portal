variable "github_oidc_subject" {
  description = "GitHub OIDC subject prefix (immutable format: repo:owner@ownerID/repo@repoID). See repo Settings > Actions > OIDC."
  type        = string
  default     = "repo:zarrar27@46780944/pdf-portal@1462886617"
}

data "aws_caller_identity" "current" {}

locals {
  account_id   = data.aws_caller_identity.current.account_id
  state_bucket = "pdf-portal-tfstate-zarrar27-2026"
  ecs_roles    = "arn:aws:iam::${local.account_id}:role/${"pdf-portal"}-ecs-*"
}

# --- 1. Trust GitHub's token issuer ---------------------------------------
resource "aws_iam_openid_connect_provider" "github" {
  url            = "https://token.actions.githubusercontent.com"
  client_id_list = ["sts.amazonaws.com"]
}

# --- 2. Role for release.yml: push images, only from the main branch -------
data "aws_iam_policy_document" "trust_main_branch" {
  statement {
    actions = ["sts:AssumeRoleWithWebIdentity"]

    principals {
      type        = "Federated"
      identifiers = [aws_iam_openid_connect_provider.github.arn]
    }

    condition {
      test     = "StringEquals"
      variable = "token.actions.githubusercontent.com:aud"
      values   = ["sts.amazonaws.com"]
    }

    condition {
      test     = "StringEquals"
      variable = "token.actions.githubusercontent.com:sub"
      values   = ["${var.github_oidc_subject}:ref:refs/heads/main"]
    }
  }
}

resource "aws_iam_role" "github_ecr_push" {
  name               = "pdf-portal-github-ecr-push"
  assume_role_policy = data.aws_iam_policy_document.trust_main_branch.json
}

data "aws_iam_policy_document" "ecr_push" {
  statement {
    sid       = "GetRegistryLogin"
    actions   = ["ecr:GetAuthorizationToken"]
    resources = ["*"]
  }

  statement {
    sid = "PushToOurRepositories"
    actions = [
      "ecr:BatchCheckLayerAvailability",
      "ecr:InitiateLayerUpload",
      "ecr:UploadLayerPart",
      "ecr:CompleteLayerUpload",
      "ecr:PutImage",
      "ecr:BatchGetImage",
      "ecr:DescribeImages",
    ]
    resources = [for repo in aws_ecr_repository.app : repo.arn]
  }
}

resource "aws_iam_role_policy" "github_ecr_push" {
  name   = "push-images"
  role   = aws_iam_role.github_ecr_push.id
  policy = data.aws_iam_policy_document.ecr_push.json
}

# --- 3. Role for deploy.yml: run Terraform in infra/app, only via the production environment
data "aws_iam_policy_document" "trust_production_env" {
  statement {
    actions = ["sts:AssumeRoleWithWebIdentity"]

    principals {
      type        = "Federated"
      identifiers = [aws_iam_openid_connect_provider.github.arn]
    }

    condition {
      test     = "StringEquals"
      variable = "token.actions.githubusercontent.com:aud"
      values   = ["sts.amazonaws.com"]
    }

    condition {
      test     = "StringEquals"
      variable = "token.actions.githubusercontent.com:sub"
      values   = ["${var.github_oidc_subject}:environment:production"]
    }
  }
}

resource "aws_iam_role" "github_deploy" {
  name               = "pdf-portal-github-deploy"
  assume_role_policy = data.aws_iam_policy_document.trust_production_env.json
}

data "aws_iam_policy_document" "deploy" {
  statement {
    sid       = "AppLayerServicesInOurRegionOnly"
    actions   = ["ec2:*", "elasticloadbalancing:*", "ecs:*", "logs:*", "cloudwatch:*", "application-autoscaling:*"]
    resources = ["*"]

    condition {
      test     = "StringEquals"
      variable = "aws:RequestedRegion"
      values   = [var.region]
    }
  }

  statement {
    sid       = "CloudFrontIsGlobal"
    actions   = ["cloudfront:*"]
    resources = ["*"]
  }


  statement {
    sid       = "ReadOurEcrRepositories"
    actions   = ["ecr:Describe*", "ecr:List*", "ecr:BatchGetImage"]
    resources = [for repo in aws_ecr_repository.app : repo.arn]
  }

  statement {
    sid       = "ReadThePdfBucketSettings"
    actions   = ["s3:ListBucket", "s3:GetBucket*"]
    resources = [aws_s3_bucket.pdfs.arn]
  }

  statement {
    sid       = "FindTopics"
    actions   = ["sns:ListTopics"]
    resources = ["*"]
  }

  statement {
    sid       = "ReadTheAlertsTopic"
    actions   = ["sns:GetTopicAttributes", "sns:ListTagsForResource"]
    resources = [aws_sns_topic.alerts.arn]
  }

  statement {
    sid = "ManageOnlyTheEcsRoles"
    actions = [
      "iam:CreateRole", "iam:DeleteRole", "iam:GetRole", "iam:TagRole", "iam:UntagRole",
      "iam:UpdateAssumeRolePolicy", "iam:PutRolePolicy", "iam:GetRolePolicy", "iam:DeleteRolePolicy",
      "iam:AttachRolePolicy", "iam:DetachRolePolicy", "iam:ListRolePolicies",
      "iam:ListAttachedRolePolicies", "iam:ListInstanceProfilesForRole",
    ]
    resources = [local.ecs_roles]
  }

  statement {
    sid       = "PassEcsRolesToEcsOnly"
    actions   = ["iam:PassRole"]
    resources = [local.ecs_roles]

    condition {
      test     = "StringEquals"
      variable = "iam:PassedToService"
      values   = ["ecs-tasks.amazonaws.com"]
    }
  }

  statement {
    sid       = "ServiceLinkedRolesForEcsAndElb"
    actions   = ["iam:CreateServiceLinkedRole"]
    resources = ["*"]

    condition {
      test     = "StringEquals"
      variable = "iam:AWSServiceName"
      values   = ["ecs.amazonaws.com", "elasticloadbalancing.amazonaws.com", "ecs.application-autoscaling.amazonaws.com"]
    }
  }

  statement {
    sid       = "AppStateBucket"
    actions   = ["s3:ListBucket"]
    resources = ["arn:aws:s3:::${local.state_bucket}"]
  }

  statement {
    sid     = "AppStateObjectsOnly"
    actions = ["s3:GetObject", "s3:PutObject", "s3:DeleteObject"]
    resources = [
      "arn:aws:s3:::${local.state_bucket}/pdf-portal/app.tfstate",
      "arn:aws:s3:::${local.state_bucket}/pdf-portal/app.tfstate.tflock",
    ]
  }
}

resource "aws_iam_role_policy" "github_deploy" {
  name   = "deploy-app-layer"
  role   = aws_iam_role.github_deploy.id
  policy = data.aws_iam_policy_document.deploy.json
}

output "github_ecr_push_role_arn" {
  value = aws_iam_role.github_ecr_push.arn
}

output "github_deploy_role_arn" {
  value = aws_iam_role.github_deploy.arn
}
