#!/usr/bin/env bash
# =============================================================================
# Helper script to build and push Docker images to ECR
#
# Prerequisites:
#   - AWS CLI v2 installed and configured
#   - Docker with buildx support
#   - Terraform outputs available (run from project root after terraform apply)
#
# Usage:
#   ./scripts/push_images.sh
# =============================================================================
set -euo pipefail

AWS_REGION="${AWS_REGION:-us-east-1}"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(dirname "$SCRIPT_DIR")"
TERRAFORM_DIR="$PROJECT_DIR/terraform"

echo "=== Retrieving ECR repository URLs from Terraform outputs ==="
cd "$TERRAFORM_DIR"

ECR_SERVICE1=$(terraform output -raw ecr_repository_url_service1)
ECR_SERVICE2=$(terraform output -raw ecr_repository_url_service2)
AWS_ACCOUNT_ID=$(aws sts get-caller-identity --query Account --output text)

echo "Service 1 ECR: $ECR_SERVICE1"
echo "Service 2 ECR: $ECR_SERVICE2"

echo ""
echo "=== Authenticating Docker to ECR ==="
aws ecr get-login-password --region "$AWS_REGION" | \
  docker login --username AWS --password-stdin \
  "$AWS_ACCOUNT_ID.dkr.ecr.$AWS_REGION.amazonaws.com"

echo ""
echo "=== Building and pushing Service 1 ==="
cd "$PROJECT_DIR/servers/service1"
docker buildx build --platform linux/amd64 -t "$ECR_SERVICE1:latest" --push .

echo ""
echo "=== Building and pushing Service 2 ==="
cd "$PROJECT_DIR/servers/service2"
docker buildx build --platform linux/amd64 -t "$ECR_SERVICE2:latest" --push .

echo ""
echo "=== Done! Images pushed to ECR ==="
echo "Service 1: $ECR_SERVICE1:latest"
echo "Service 2: $ECR_SERVICE2:latest"
