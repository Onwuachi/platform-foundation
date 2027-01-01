#!/usr/bin/env bash
set -euo pipefail
export AWS_REGION=us-east-1
ACCT=$(aws sts get-caller-identity --query Account --output text)
B="dop-lab-pipe-${ACCT}"

# App stack first: it needs DeployRole, which lives in the pipeline stack
aws cloudformation delete-stack --stack-name dop-lab-app
aws cloudformation wait stack-delete-complete --stack-name dop-lab-app

if aws s3api head-bucket --bucket "$B" >/dev/null 2>&1; then
  for kind in Versions DeleteMarkers; do
    aws s3api list-object-versions --bucket "$B" \
      --query "${kind}[].[Key,VersionId]" --output text |
    while IFS=$'\t' read -r key ver; do
      if [ -n "$ver" ]; then
        aws s3api delete-object --bucket "$B" --key "$key" --version-id "$ver" >/dev/null
      fi
    done
  done
fi

aws cloudformation delete-stack --stack-name dop-lab-pipeline
aws cloudformation wait stack-delete-complete --stack-name dop-lab-pipeline
echo "dop-lab-app and dop-lab-pipeline deleted"
