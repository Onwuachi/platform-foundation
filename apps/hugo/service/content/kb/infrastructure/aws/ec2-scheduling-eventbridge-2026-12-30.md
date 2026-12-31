---
title: "Moving Platform Up/Down to EventBridge Scheduler"
date: 2026-12-30
description: "Replaced late-running GitHub Actions cron jobs with timezone-aware EventBridge schedules, and pinned the ops AMI to a promoted SSM parameter."
tags: ["aws", "eventbridge", "terraform", "ssm", "github-actions", "cost"]
categories: ["infrastructure"]
summary: "GitHub scheduled runs were starting 7 to 8 hours late. EventBridge Scheduler now starts and stops ops-01 in America/Chicago time, with no Lambda. First scheduled run still to be verified."
---

## Problem

`platform-up` and `platform-down` ran hours late. Their logs showed the delay
happened before the job started: GitHub's `schedule:` trigger is best-effort.
GitHub cron is also UTC only, so the Central time comments drifted with DST.

## Approach

| Schedule | Time (America/Chicago) | Action |
|---|---|---|
| `platform-up` | 9:15 AM | EC2 `StartInstances` |
| `platform-down` | 10:15 PM | SSM runs `platform-shutdown.sh`, then `shutdown -h +1` |

- A plain start is enough because `platform-rehydrate.service` runs on boot.
- An OS shutdown stops (not terminates) the instance, because the shutdown
  behavior is `stop`.
- Both GitHub workflows are now `workflow_dispatch` only.

## Snags

- **Plan wanted to delete CloudTrail and the budget.** The checkout was behind
  `main`. Fix: plan from a clean worktree of `origin/main`.
- **DNS records showed as replaced.** A leftover module `depends_on` delayed the
  zone lookup. Removed.
- **Instance showed as replaced.** Terraform read the `latest` AMI. It now reads
  `/devopslab/ami/ops/promoted`.

## Verify

```bash
aws scheduler list-schedules --region us-east-1 \
  --query 'Schedules[].[Name,State]' --output table

aws ec2 describe-instances --region us-east-1 \
  --filters "Name=tag:Role,Values=ops" \
  --query 'Reservations[].Instances[].[State.Name,LaunchTime]' --output table

curl -sS -o /dev/null -w "%{http_code}\n" https://onwuachi.com
```

## Cheat sheet: promote a new AMI

```bash
AMI=$(aws ssm get-parameter --region us-east-1 \
  --name /devopslab/ami/ops/latest --query Parameter.Value --output text)

aws ssm put-parameter --region us-east-1 \
  --name /devopslab/ami/ops/promoted --type String --value "$AMI" --overwrite
```

Then run `terraform plan`, review the instance replacement, and apply.

## Open items

- Verify the first scheduled start and stop.
- Packer prune must never delete the promoted AMI.
- Grafana is crash looping on a failed database migration.
- Scheduled starts run no HAProxy, container or HTTPS checks.
