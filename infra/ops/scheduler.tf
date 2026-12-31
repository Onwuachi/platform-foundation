# infra/ops/scheduler.tf
# Daily platform up/down via EventBridge Scheduler (timezone and DST aware).

data "aws_caller_identity" "scheduler" {}
data "aws_region" "scheduler" {}

data "aws_iam_policy_document" "scheduler_trust" {
  statement {
    actions = ["sts:AssumeRole"]

    principals {
      type        = "Service"
      identifiers = ["scheduler.amazonaws.com"]
    }

    condition {
      test     = "StringEquals"
      variable = "aws:SourceAccount"
      values   = [data.aws_caller_identity.scheduler.account_id]
    }
  }
}

resource "aws_iam_role" "scheduler" {
  name               = "platform-scheduler-role"
  assume_role_policy = data.aws_iam_policy_document.scheduler_trust.json
}

data "aws_iam_policy_document" "scheduler" {
  statement {
    sid       = "StartOpsInstance"
    actions   = ["ec2:StartInstances"]
    resources = [aws_instance.ops.arn]
  }

  # SendCommand is checked against both the instance and the document
  statement {
    sid     = "RunShutdownOnOpsInstance"
    actions = ["ssm:SendCommand"]
    resources = [
      aws_instance.ops.arn,
      "arn:aws:ssm:${data.aws_region.scheduler.region}::document/AWS-RunShellScript",
    ]
  }
}

resource "aws_iam_role_policy" "scheduler" {
  name   = "platform-scheduler"
  role   = aws_iam_role.scheduler.id
  policy = data.aws_iam_policy_document.scheduler.json
}

resource "aws_scheduler_schedule" "platform_up" {
  name                         = "platform-up"
  schedule_expression          = "cron(15 9 * * ? *)" # 9:15 AM Central
  schedule_expression_timezone = "America/Chicago"

  flexible_time_window {
    mode = "OFF"
  }

  target {
    arn      = "arn:aws:scheduler:::aws-sdk:ec2:startInstances"
    role_arn = aws_iam_role.scheduler.arn

    input = jsonencode({
      InstanceIds = [aws_instance.ops.id]
    })

    retry_policy {
      maximum_retry_attempts       = 3
      maximum_event_age_in_seconds = 3600
    }
  }
}

resource "aws_scheduler_schedule" "platform_down" {
  name                         = "platform-down"
  schedule_expression          = "cron(15 22 * * ? *)" # 10:15 PM Central
  schedule_expression_timezone = "America/Chicago"

  flexible_time_window {
    mode = "OFF"
  }

  target {
    arn      = "arn:aws:scheduler:::aws-sdk:ssm:sendCommand"
    role_arn = aws_iam_role.scheduler.arn

    # Graceful shutdown, then the OS powers off (EC2 "stop").
    # It powers off even if the script fails, so you don't pay overnight.
    input = jsonencode({
      DocumentName = "AWS-RunShellScript"
      InstanceIds  = [aws_instance.ops.id]
      Parameters = {
        commands = [
          "/usr/local/bin/platform-shutdown.sh || echo 'platform-shutdown.sh failed'",
          "shutdown -h +1",
        ]
      }
    })

    retry_policy {
      maximum_retry_attempts       = 3
      maximum_event_age_in_seconds = 3600
    }
  }
}
