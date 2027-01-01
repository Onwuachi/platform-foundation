---
title: "CodePipeline Lab: CloudFormation Deploy with Manual Approval"
date: 2027-01-01
description: "Create a change set, pause for approval, then execute that exact change set."
tags: ["aws", "codepipeline", "cloudformation", "iam", "dop-c02"]
categories: ["training"]
summary: "Approve and reject paths, the two deploy roles, and the few commands worth recognizing."
---

## Why
No infrastructure change should run unseen. The change set is the preview; execute is the apply.

## Flow

    Source -> Build (image.json) -> CreateChangeSet -> Approve -> ExecuteChangeSet

`ImageUri` is passed from the build with `Fn::GetParam` on `image.json`.

## Roles
| Role | Does |
|---|---|
| PipelineRole | Calls CloudFormation and passes DeployRole (`iam:PassRole`) |
| DeployRole | Creates the resources |

## Cost
No hourly resources. Build and pipeline minutes only; manual approval is free.

## Deploy
Create and execute a change set for `labs/dop-c02/cicd/pipeline.yaml` (stack `dop-lab-pipeline`),
then zip `Dockerfile buildspec.yml app-stack.yaml app-config.json` from `labs/dop-c02/app`
and upload it to `s3://dop-lab-pipe-<account-id>/source/app.zip`.

## Approve or reject
Get the token from `get-pipeline-state`, then call `put-approval-result`
with `status=Approved` or `status=Rejected` (stage `Deploy`, action `Approve`).

## Verification
| Test | Expected | Observed |
|---|---|---|
| Waiting at the gate, first run | Stack `REVIEW_IN_PROGRESS`, no parameter | Same |
| Approve | Stack `CREATE_COMPLETE`, parameter = `build-1` | Same |
| Reject second run | Execution `Failed`, parameter still `build-1` | Same |

Status can lag a few seconds behind the rejection. Rejecting is not a rollback: nothing changed.
The rejected image is still in ECR, because approval gates the deploy, not the build.

## Teardown
`./labs/dop-c02/scripts/pipeline-down.sh`
It deletes `dop-lab-app` first, because that stack needs DeployRole to delete itself.

## Commands worth recognizing
| Question | Command |
|---|---|
| Where is it stuck? | `aws codepipeline get-pipeline-state` |
| Why did the build fail? | `aws logs tail /aws/codebuild/<project>` |
| What will change? | `aws cloudformation describe-change-set` |
| Why did the stack fail? | `aws cloudformation describe-stack-events` |

## Cheat sheet
- `CHANGE_SET_REPLACE`, then approval, then `CHANGE_SET_EXECUTE`.
- Unanswered approvals fail after 7 days by default.
- Approval notifications use SNS; approvers need `codepipeline:PutApprovalResult`.
- Resource access denied points to the CloudFormation role; `iam:PassRole` denied points to the pipeline role.
- Terraform: `plan -out`, review, then `apply` of the saved plan.
