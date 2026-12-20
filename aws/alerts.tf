# Says when something other than a release signs as the GitHub App, when somebody changes who may, and when the account
# costs money. CloudTrail records it, CloudWatch compares it, and SNS sends it.
locals {
  trail     = "poc-myci"
  trail_arn = "arn:aws:cloudtrail:eu-west-2:${data.aws_caller_identity.current.account_id}:trail/${local.trail}"
  alerts = {
    foreign-signature = {
      description = "Something other than the role of release.yml used, or tried to use, the signing key of the GitHub App. No release does that."
      pattern     = "{ ($.eventSource = \"kms.amazonaws.com\") && ($.eventName = \"Sign\") && (($.userIdentity.sessionContext.sessionIssuer.arn NOT EXISTS) || ($.userIdentity.sessionContext.sessionIssuer.arn != \"${aws_iam_role.promoter.arn}\")) }"
    }
    signing-changed = {
      description = "Somebody changed IAM, KMS or CloudTrail, which decide who may sign and who notices. Expected only after terraform apply in github-config/aws."
      pattern     = "{ ($.readOnly IS FALSE) && (($.eventSource = \"iam.amazonaws.com\") || ($.eventSource = \"kms.amazonaws.com\") || ($.eventSource = \"cloudtrail.amazonaws.com\")) }"
    }
  }
}

# Who gets the alerts is not in this repo, because it is public. The README says how to subscribe.
resource "aws_sns_topic" "alerts" {
  name = "poc-myci-alerts"
}

data "aws_iam_policy_document" "alerts" {
  statement {
    actions   = ["sns:Publish"]
    resources = [aws_sns_topic.alerts.arn]
    principals {
      type        = "Service"
      identifiers = ["budgets.amazonaws.com", "cloudwatch.amazonaws.com"]
    }
    condition {
      test     = "StringEquals"
      variable = "aws:SourceAccount"
      values   = [data.aws_caller_identity.current.account_id]
    }
  }
}

resource "aws_sns_topic_policy" "alerts" {
  arn    = aws_sns_topic.alerts.arn
  policy = data.aws_iam_policy_document.alerts.json
}

resource "aws_budgets_budget" "month" {
  name         = "poc-myci"
  budget_type  = "COST"
  limit_amount = "10"
  limit_unit   = "USD"
  time_unit    = "MONTHLY"
  dynamic "notification" {
    for_each = { ACTUAL = 50, FORECASTED = 100 }
    content {
      notification_type         = notification.key
      threshold                 = notification.value
      threshold_type            = "PERCENTAGE"
      comparison_operator       = "GREATER_THAN"
      subscriber_sns_topic_arns = [aws_sns_topic.alerts.arn]
    }
  }
  depends_on = [aws_sns_topic_policy.alerts]
}

resource "aws_s3_bucket" "trail" {
  bucket = "poc-myci-cloudtrail-035262716141"
  lifecycle { prevent_destroy = true }
}

resource "aws_s3_bucket_public_access_block" "trail" {
  bucket                  = aws_s3_bucket.trail.id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_s3_bucket_lifecycle_configuration" "trail" {
  bucket = aws_s3_bucket.trail.id
  rule {
    id     = "keep-a-year"
    status = "Enabled"
    filter {}
    expiration { days = 365 }
  }
}

data "aws_iam_policy_document" "trail_bucket" {
  statement {
    actions   = ["s3:GetBucketAcl"]
    resources = [aws_s3_bucket.trail.arn]
    principals {
      type        = "Service"
      identifiers = ["cloudtrail.amazonaws.com"]
    }
    condition {
      test     = "StringEquals"
      variable = "aws:SourceArn"
      values   = [local.trail_arn]
    }
  }
  statement {
    actions   = ["s3:PutObject"]
    resources = ["${aws_s3_bucket.trail.arn}/AWSLogs/${data.aws_caller_identity.current.account_id}/*"]
    principals {
      type        = "Service"
      identifiers = ["cloudtrail.amazonaws.com"]
    }
    condition {
      test     = "StringEquals"
      variable = "aws:SourceArn"
      values   = [local.trail_arn]
    }
    condition {
      test     = "StringEquals"
      variable = "s3:x-amz-acl"
      values   = ["bucket-owner-full-control"]
    }
  }
}

resource "aws_s3_bucket_policy" "trail" {
  bucket     = aws_s3_bucket.trail.id
  policy     = data.aws_iam_policy_document.trail_bucket.json
  depends_on = [aws_s3_bucket_public_access_block.trail]
}

resource "aws_cloudwatch_log_group" "trail" {
  name              = "poc-myci-cloudtrail"
  retention_in_days = 90
}

data "aws_iam_policy_document" "trail_trust" {
  statement {
    actions = ["sts:AssumeRole"]
    principals {
      type        = "Service"
      identifiers = ["cloudtrail.amazonaws.com"]
    }
    condition {
      test     = "StringEquals"
      variable = "aws:SourceArn"
      values   = [local.trail_arn]
    }
  }
}

data "aws_iam_policy_document" "trail_logs" {
  statement {
    actions   = ["logs:CreateLogStream", "logs:PutLogEvents"]
    resources = ["${aws_cloudwatch_log_group.trail.arn}:log-stream:*"]
  }
}

resource "aws_iam_role" "trail" {
  name               = "poc-myci-cloudtrail"
  description        = "CloudTrail writes its events to CloudWatch"
  assume_role_policy = data.aws_iam_policy_document.trail_trust.json
}

resource "aws_iam_role_policy" "trail" {
  name   = "write-events"
  role   = aws_iam_role.trail.id
  policy = data.aws_iam_policy_document.trail_logs.json
}

# All regions, because IAM reports its events in us-east-1.
resource "aws_cloudtrail" "account" {
  name                       = local.trail
  s3_bucket_name             = aws_s3_bucket.trail.id
  is_multi_region_trail      = true
  enable_log_file_validation = true
  cloud_watch_logs_group_arn = "${aws_cloudwatch_log_group.trail.arn}:*"
  cloud_watch_logs_role_arn  = aws_iam_role.trail.arn
  depends_on                 = [aws_iam_role_policy.trail, aws_s3_bucket_policy.trail]
}

resource "aws_cloudwatch_log_metric_filter" "alert" {
  for_each       = local.alerts
  name           = each.key
  log_group_name = aws_cloudwatch_log_group.trail.name
  pattern        = each.value.pattern
  metric_transformation {
    namespace = "poc-myci"
    name      = each.key
    value     = "1"
  }
}

resource "aws_cloudwatch_metric_alarm" "alert" {
  for_each            = local.alerts
  alarm_name          = "poc-myci-${each.key}"
  alarm_description   = each.value.description
  namespace           = "poc-myci"
  metric_name         = each.key
  statistic           = "Sum"
  period              = 300
  evaluation_periods  = 1
  threshold           = 1
  comparison_operator = "GreaterThanOrEqualToThreshold"
  treat_missing_data  = "notBreaching"
  alarm_actions       = [aws_sns_topic.alerts.arn]
  depends_on          = [aws_cloudwatch_log_metric_filter.alert, aws_sns_topic_policy.alerts]
}

output "alerts_topic" { value = aws_sns_topic.alerts.arn }
