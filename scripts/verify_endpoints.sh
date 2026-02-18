#!/usr/bin/env bash
# =============================================================================
# Verification Script for Microservices Deployment
# Tests ALB endpoints and ECR repositories, exits non-zero on any failure.
#
# Usage:
#   ./verify_endpoints.sh <ALB_DNS>
#   ALB_DNS=<alb-dns> ./verify_endpoints.sh
# =============================================================================
set -euo pipefail

# Colors for output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
NC='\033[0m' # No Color

ALB_DNS="${1:-${ALB_DNS:-}}"
AWS_REGION="${AWS_REGION:-us-east-1}"
FAILURES=0
TESTS=0

# Print a section header
header() {
  echo ""
  echo -e "${YELLOW}=== $1 ===${NC}"
}

# Test an HTTP endpoint
test_endpoint() {
  local url="$1"
  local expected_body="$2"
  local description="$3"
  TESTS=$((TESTS + 1))

  echo -n "  Testing $description ... "

  # Make the request, capture status code
  local http_code
  http_code=$(curl -s --max-time 10 -o /dev/null -w "%{http_code}" "$url" 2>/dev/null) || true

  # Make the request again for body
  local body
  body=$(curl -s --max-time 10 "$url" 2>/dev/null) || true

  if [[ "$http_code" == "200" ]]; then
    if echo "$body" | grep -q "$expected_body"; then
      echo -e "${GREEN}PASS${NC} (HTTP 200, body contains '$expected_body')"
    else
      echo -e "${RED}FAIL${NC} (HTTP 200, but body missing '$expected_body')"
      echo "    Response: $body"
      FAILURES=$((FAILURES + 1))
    fi
  else
    echo -e "${RED}FAIL${NC} (HTTP $http_code)"
    FAILURES=$((FAILURES + 1))
  fi
}

# Test an ECR repository exists
test_ecr_repo() {
  local repo_name="$1"
  TESTS=$((TESTS + 1))

  echo -n "  Checking ECR repository '$repo_name' ... "

  local repo_uri
  repo_uri=$(aws ecr describe-repositories \
    --repository-names "$repo_name" \
    --region "$AWS_REGION" \
    --query 'repositories[0].repositoryUri' \
    --output text 2>/dev/null) || true

  if [[ -n "$repo_uri" && "$repo_uri" != "None" ]]; then
    echo -e "${GREEN}PASS${NC} ($repo_uri)"
  else
    echo -e "${RED}FAIL${NC} (repository not found)"
    FAILURES=$((FAILURES + 1))
  fi
}

# Test ECR repository has images
test_ecr_images() {
  local repo_name="$1"
  TESTS=$((TESTS + 1))

  echo -n "  Checking ECR images in '$repo_name' ... "

  local image_count
  image_count=$(aws ecr list-images \
    --repository-name "$repo_name" \
    --region "$AWS_REGION" \
    --query 'length(imageIds)' \
    --output text 2>/dev/null) || true

  if [[ -n "$image_count" && "$image_count" -gt 0 ]]; then
    echo -e "${GREEN}PASS${NC} ($image_count image(s) found)"
  else
    echo -e "${RED}FAIL${NC} (no images found)"
    FAILURES=$((FAILURES + 1))
  fi
}

# =============================================================================
# Main
# =============================================================================
echo "============================================"
echo "  Microservices Deployment Verification"
echo "============================================"

# Validate ALB_DNS is provided
if [[ -z "$ALB_DNS" ]]; then
  echo -e "${RED}Error: ALB_DNS not provided.${NC}"
  echo "Usage: $0 <ALB_DNS>"
  echo "   or: ALB_DNS=<alb-dns> $0"
  exit 1
fi

echo "ALB DNS: $ALB_DNS"
echo "Region:  $AWS_REGION"

# --- Test ALB Endpoints ---
header "ALB Endpoint Tests"

test_endpoint "http://$ALB_DNS/service1" "Service 1" "GET /service1"
test_endpoint "http://$ALB_DNS/service2" "Service 2" "GET /service2"

# --- Test ECR Repositories ---
header "ECR Repository Tests"

test_ecr_repo "service1"
test_ecr_repo "service2"
test_ecr_images "service1"
test_ecr_images "service2"

# --- Summary ---
header "Summary"
PASSED=$((TESTS - FAILURES))
echo "  Tests run: $TESTS"
echo -e "  Passed:    ${GREEN}$PASSED${NC}"

if [[ $FAILURES -gt 0 ]]; then
  echo -e "  Failed:    ${RED}$FAILURES${NC}"
  echo ""
  echo -e "${RED}VERIFICATION FAILED${NC}"
  exit 1
else
  echo -e "  Failed:    ${GREEN}0${NC}"
  echo ""
  echo -e "${GREEN}ALL CHECKS PASSED${NC}"
  exit 0
fi
