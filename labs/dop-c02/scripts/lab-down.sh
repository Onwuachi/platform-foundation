#!/usr/bin/env bash
# Tear down the dop-lab stacks, stack set and buckets. Safe to re-run.
set -euo pipefail
export AWS_REGION=us-east-1
HERE="$(cd "$(dirname "$0")" && pwd)"
ACCT=$(aws sts get-caller-identity --query Account --output text)

# Delete every object, version and delete marker so the bucket can be removed
empty_bucket() {
  local b="$1" kind key ver
  aws s3api head-bucket --bucket "$b" 2>/dev/null || return 0
  aws s3 rm "s3://$b" --recursive
  for kind in Versions DeleteMarkers; do
    aws s3api list-object-versions --bucket "$b" \
      --query "${kind}[].[Key,VersionId]" --output text |
    while IFS=$'\t' read -r key ver; do
      if [ -n "$ver" ]; then
        aws s3api delete-object --bucket "$b" --key "$key" --version-id "$ver" >/dev/null
      fi
    done
  done
}

# 1. Stack instances, then the stack set
if aws cloudformation describe-stack-set --stack-set-name dop-lab-marker >/dev/null 2>&1; then
  N=$(aws cloudformation list-stack-instances --stack-set-name dop-lab-marker \
    --query 'length(Summaries)' --output text)
  if [ "$N" -gt 0 ]; then
    OP=$(aws cloudformation delete-stack-instances --stack-set-name dop-lab-marker \
      --accounts "$ACCT" --regions us-east-1 us-east-2 --no-retain-stacks \
      --query OperationId --output text)
    "$HERE/ss-wait.sh" "$OP"
  fi
  aws cloudformation delete-stack-set --stack-set-name dop-lab-marker
fi

# 2. Root stack (nested stacks go with it), then the roles
empty_bucket "dop-lab-${ACCT}-data"
for S in dop-lab-root dop-lab-stackset-roles; do
  aws cloudformation delete-stack --stack-name "$S"
  aws cloudformation wait stack-delete-complete --stack-name "$S"
done

# 3. Artifacts bucket (created by lab-up.sh, not by CloudFormation)
ART="dop-lab-artifacts-${ACCT}"
empty_bucket "$ART"
if aws s3api head-bucket --bucket "$ART" 2>/dev/null; then
  aws s3 rb "s3://$ART"
fi

# 4. Verify: all of these should come back empty
echo "--- buckets"
aws s3api list-buckets --query "Buckets[?contains(Name,'dop-lab')].Name" --output text
for R in us-east-1 us-east-2; do
  echo "--- stacks and Lambda log groups in $R"
  aws cloudformation describe-stacks --region "$R" \
    --query "Stacks[?contains(StackName,'dop-lab')].StackName" --output text
  aws logs describe-log-groups --region "$R" \
    --log-group-name-prefix /aws/lambda/dop-lab \
    --query 'logGroups[].logGroupName' --output text
done
