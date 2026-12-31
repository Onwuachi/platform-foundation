---
title: "CodePipeline Lab: S3 Source to CodeBuild to ECR"
date: 2026-12-30
description: "An S3 upload triggers a pipeline through EventBridge and pushes a Docker image to ECR."
tags: ["aws", "codepipeline", "codebuild", "ecr", "eventbridge", "dop-c02"]
categories: ["training"]
summary: "How the trigger chain works, how to verify it, what fails and why, and how to tear it down."
---

## Why
CodePipeline orchestrates, CodeBuild does the work, and S3 carries artifacts between stages.

## Flow

    upload app.zip -> S3 (versioned, EventBridge on) -> EventBridge rule
      -> TriggerRole -> CodePipeline: Source -> Build -> ECR

S3 does not call CodePipeline. It emits an event; a rule matches it and starts the pipeline.

## Cost
No hourly resources. Build minutes, pipeline action minutes and ECR storage: expect cents.

## Deploy
From the repo root on the infra branch:

    aws cloudformation deploy --template-file labs/dop-c02/cicd/pipeline.yaml \
      --stack-name dop-lab-pipeline --capabilities CAPABILITY_IAM \
      --tags Project=dop-lab --no-execute-changeset

Review the change set, then run `aws cloudformation execute-change-set` with its ARN.
The first run fails at Source because no object exists yet. This is expected.

## Trigger

    ACCT=$(aws sts get-caller-identity --query Account --output text)
    (cd labs/dop-c02/app && python3 -m zipfile -c /tmp/app.zip Dockerfile buildspec.yml)
    aws s3 cp /tmp/app.zip "s3://dop-lab-pipe-${ACCT}/source/app.zip"

`buildspec.yml` must be at the root of the zip.

## Verification

    aws codepipeline get-pipeline-state --name dop-lab-pipeline \
      --query 'stageStates[].[stageName,latestExecution.status]' --output table
    aws ecr describe-images --repository-name dop-lab-app \
      --query 'imageDetails[].imageTags[0]' --output text

Expected: both stages `Succeeded`, image `build-1`.
Negative test: uploading `source/other.zip` starts no new execution.

## Failure modes
| Symptom | Check |
|---|---|
| Upload does not start the pipeline | Bucket EventBridge notifications, rule key, target role |
| `docker build` cannot reach the daemon | `PrivilegedMode: true` |
| Image push denied | CodeBuild role ECR permissions |
| Push after a failed build | `post_build` runs anyway; test `CODEBUILD_BUILD_SUCCEEDING` |

## Teardown
`./labs/dop-c02/scripts/pipeline-down.sh`
It empties every object version first, because a non-empty bucket blocks stack deletion.

## Cheat sheet
- S3 source requires bucket versioning.
- Use an EventBridge trigger with `PollForSourceChanges: false`.
- `buildspec.yml` drives CodeBuild; `appspec.yml` drives CodeDeploy.
- `EmptyOnDelete` lets CloudFormation delete an ECR repository that holds images.
- Declare log groups with retention so they are deleted with the stack.
- Source emits, rule matches, target acts, role permits.
- Terraform: `terraform plan` is the closest match to a change set.
