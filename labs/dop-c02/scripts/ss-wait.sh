#!/usr/bin/env bash
# Wait for a StackSet operation; exit non-zero unless it SUCCEEDED.
set -euo pipefail
OP="$1"
while true; do
  S=$(aws cloudformation describe-stack-set-operation \
    --stack-set-name dop-lab-marker --operation-id "$OP" \
    --query 'StackSetOperation.Status' --output text)
  echo "status: $S"
  case "$S" in
    RUNNING|QUEUED|STOPPING) sleep 5 ;;
    SUCCEEDED) exit 0 ;;
    *)
      aws cloudformation list-stack-set-operation-results \
        --stack-set-name dop-lab-marker --operation-id "$OP" --output table
      exit 1 ;;
  esac
done
