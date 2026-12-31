---
title: "CloudFormation Lab: Proving Teardown and Recreate"
date: 2026-12-30
description: "Destroy a nested-stack and StackSet lab completely, then rebuild it from code."
tags: ["aws", "cloudformation", "stacksets", "dop-c02", "runbook"]
categories: ["training"]
summary: "Teardown order, the leftovers CloudFormation does not own, and how to verify a clean rebuild."
---

## Why
Infrastructure as code is only proven when you can delete it and get it back.
A teardown script that has never run is an assumption.

## Layout

    lab-up.sh      -> artifacts bucket -> package -> root (Storage, IAM, Custom)
    stackset-up.sh -> roles stack -> stack set -> us-east-1 -> us-east-2
    lab-down.sh    -> instances -> stack set -> data bucket -> root -> roles -> artifacts bucket

## Cost
No hourly resources. A few small S3 objects and a rarely invoked Lambda: about $0/day.

## Procedure
Run from the repo root on the infra branch.

1. `./labs/dop-c02/scripts/lab-down.sh`
2. `./labs/dop-c02/scripts/lab-up.sh`
3. `./labs/dop-c02/scripts/stackset-up.sh`

## Verification
After teardown: no dop-lab buckets or stacks in either region.

After rebuild:

    aws cloudformation describe-stacks \
      --query "Stacks[?contains(StackName,'dop-lab')].[StackName,StackStatus]" --output table
    aws cloudformation list-stack-instances --stack-set-name dop-lab-marker \
      --query 'Summaries[].[Region,Status]' --output table

Expected: stacks `CREATE_COMPLETE`, both instances `CURRENT`.

## Problems found in the first teardown script
| Problem | Effect | Fix |
|---|---|---|
| Artifacts bucket made with `aws s3 mb` | Never deleted, untagged | Delete it explicitly |
| Waiter exited 0 on `FAILED` | Script carried on after errors | Exit 1 unless `SUCCEEDED` |
| `s3 rm` keeps object versions | Versioned bucket cannot be deleted | Delete versions and markers |
| No region set | Depends on the caller's shell | Export `AWS_REGION` |

## Leftover: Lambda log group
Lambda created the log group, so CloudFormation does not delete it, and it never expires.
Find it with `aws logs describe-log-groups --log-group-name-prefix /aws/lambda/dop-lab`,
then `aws logs delete-log-group --log-group-name <name>`.
Better: declare `AWS::Logs::LogGroup` with `RetentionInDays` in the template.

## Cheat sheet
- Delete stack instances before the stack set.
- `--no-retain-stacks` deletes the instance stacks; retaining leaves them unmanaged.
- A non-empty S3 bucket fails stack deletion.
- Deleting the root stack deletes its nested stacks.
- `UPDATE_ROLLBACK_COMPLETE` can be updated; `ROLLBACK_COMPLETE` (failed create) must be deleted.
- A custom resource that never responds leaves the stack waiting (default timeout 1 hour).
- Terraform: `terraform destroy` is the teardown; there is no direct StackSets equivalent
  (use provider aliases or a pipeline per account and region).
