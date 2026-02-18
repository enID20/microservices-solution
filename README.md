# Microservices Deployment - Solution

## Architecture Overview

This solution deploys two containerized Flask microservices to AWS using a fully automated Infrastructure-as-Code approach with Terraform. The architecture provides high availability across two Availability Zones, path-based routing via an Application Load Balancer, and optional auto-scaling.

**AWS Region:** us-east-1 (N. Virginia)

## Architecture Diagram

```
                            Internet
                               |
                        +------+------+
                        |     ALB     |
                        |  (port 80)  |
                        +------+------+
                          /         \
                 /service1*      /service2*
                    /                 \
        +-----------+---+    +---------+---------+
        | Target Group  |    | Target Group      |
        | service1:5000 |    | service2:5001     |
        +-------+-------+    +--------+----------+
                |                      |
        +-------+----------------------+-------+
                       |
            +----------+----------+
            |   Same AZ (AZ1)     |
            |   Subnet 10.0.1.x   |
            |                     |
            | +-------+ +-------+ |
            | | EC2-1 | | EC2-2 | |
            | +---+---+ +---+---+ |
            |     |          |    |
            | +---+---+ +---+---+ |
            | |Docker | |Docker | |
            | |Compose| |Compose| |
            | |       | |       | |
            | |svc1   | |svc1   | |
            | |:5000  | |:5000  | |
            | |svc2   | |svc2   | |
            | |:5001  | |:5001  | |
            | +-------+ +-------+ |
            +---------------------+

  +----------+    +----------+
  |   ECR    |    |   ECR    |
  | service1 |    | service2 |
  +----------+    +----------+

  VPC: 10.0.0.0/16
  ├── Public Subnet AZ1: 10.0.1.0/24 (us-east-1a) ← EC2 instances here
  └── Public Subnet AZ2: 10.0.2.0/24 (us-east-1b) ← ALB requires 2 AZs
```

### Bonus: Auto Scaling Architecture

```
  When enable_asg = true:

  ASG (min=2, desired=2, max=4)
  ├── Launch Template (Ubuntu 24.04, Docker, user-data)
  ├── Attached to: service1 Target Group
  ├── Attached to: service2 Target Group
  └── Scaling Policy: CPU > 40% → scale out
```

## Components Summary

| Component | Details |
|-----------|---------|
| **VPC** | 10.0.0.0/16 with 2 public subnets across us-east-1a and us-east-1b |
| **ECR** | 2 private repositories (service1, service2) with image scanning |
| **EC2** | 2x t2.micro Ubuntu 24.04 instances in the same AZ with Docker CE + Docker Compose |
| **ALB** | Internet-facing, port 80, path-based routing (/service1, /service2) |
| **Security Groups** | ALB: HTTP/HTTPS public. EC2: SSH from admin IP only, ports 5000/5001 from ALB only |
| **IAM** | EC2 instance profile with AmazonEC2ContainerRegistryReadOnly (least privilege) |
| **ASG (Bonus)** | Launch Template, min=2/desired=2/max=4, CPU target tracking at 40% |

## Prerequisites

Before deploying, ensure you have the following installed:

```bash
# Install via Homebrew (macOS)
brew install awscli terraform
brew install --cask docker

# Verify installations
aws --version
terraform --version
docker --version
```

You also need:
- An **AWS account** with appropriate permissions
- **AWS CLI configured** with credentials: `aws configure`
- An **EC2 Key Pair** created in us-east-1: `aws ec2 create-key-pair --key-name my-key --region us-east-1`
- Your **public IP address**: `curl -s ifconfig.me`

## Local Build & Test

Before deploying to AWS, build and verify the services locally:

```bash
# Build and run both services
cd servers
docker compose up --build -d

# Verify services are working
curl http://localhost:5000/health
curl http://localhost:5001/health
curl http://localhost:5000/service1
curl http://localhost:5001/service2

# Stop local services
docker compose down
```

> **Note (macOS Apple Silicon):** When building images for EC2 deployment later, use `docker buildx build --platform linux/amd64` to ensure compatibility. See Step 3 below.

## Deployment Steps

### Step 1: Configure Terraform Variables

```bash
cd terraform/
cp terraform.tfvars.example terraform.tfvars
```

Edit `terraform.tfvars`:
```hcl
my_ip         = "YOUR_PUBLIC_IP/32"    # e.g., "203.0.113.50/32"
key_pair_name = "your-key-pair-name"   # Must exist in us-east-1
```

### Step 2: Initialize and Deploy ECR Repositories

Deploy ECR first so we can push images before EC2 instances boot:

```bash
terraform init
terraform apply -target=aws_ecr_repository.service1 -target=aws_ecr_repository.service2
```

### Step 3: Build and Push Docker Images to ECR

```bash
# From the project root directory
./scripts/push_images.sh
```

Or manually:
```bash
AWS_ACCOUNT_ID=$(aws sts get-caller-identity --query Account --output text)
aws ecr get-login-password --region us-east-1 | \
  docker login --username AWS --password-stdin $AWS_ACCOUNT_ID.dkr.ecr.us-east-1.amazonaws.com

# Build for linux/amd64 (required on Apple Silicon Macs)
cd servers/service1
docker buildx build --platform linux/amd64 -t $AWS_ACCOUNT_ID.dkr.ecr.us-east-1.amazonaws.com/service1:latest --push .

cd ../service2
docker buildx build --platform linux/amd64 -t $AWS_ACCOUNT_ID.dkr.ecr.us-east-1.amazonaws.com/service2:latest --push .
```

### Step 4: Deploy Full Infrastructure

```bash
cd terraform/
terraform apply
```

This creates: VPC, subnets, IGW, security groups, IAM roles, 2x EC2 instances, ALB, target groups, and listener rules.

Note the outputs:
- `alb_dns_name` - ALB DNS for accessing services
- `ec2_public_ips` - EC2 instance IPs for SSH access
- `ecr_repository_url_*` - ECR image URIs

### Step 5: Wait for EC2 Initialization (~3-5 minutes)

EC2 user-data installs Docker, authenticates to ECR, pulls images, and starts containers.

```bash
# SSH into an instance to monitor progress
ssh -i ~/.ssh/your-key.pem ubuntu@<EC2_PUBLIC_IP>

# Watch user-data execution
sudo tail -f /var/log/user-data.log

# Verify Docker is installed
docker info

# Verify containers are running
docker ps

# Test services locally on the instance
curl localhost:5000/health
curl localhost:5001/health
curl localhost:5000/service1
curl localhost:5001/service2
```

### Step 6: Test via ALB

```bash
ALB_DNS=$(cd terraform && terraform output -raw alb_dns_name)
curl http://$ALB_DNS/service1
curl http://$ALB_DNS/service2
```

### Step 7: Run Verification Script

```bash
./scripts/verify_endpoints.sh $ALB_DNS
```

Expected output:
```
============================================
  Microservices Deployment Verification
============================================
ALB DNS: microservices-demo-alb-123456.us-east-1.elb.amazonaws.com
Region:  us-east-1

=== ALB Endpoint Tests ===
  Testing GET /service1 ... PASS (HTTP 200, body contains 'Service 1')
  Testing GET /service2 ... PASS (HTTP 200, body contains 'Service 2')

=== ECR Repository Tests ===
  Checking ECR repository 'service1' ... PASS
  Checking ECR repository 'service2' ... PASS
  Checking ECR images in 'service1' ... PASS (1 image(s) found)
  Checking ECR images in 'service2' ... PASS (1 image(s) found)

=== Summary ===
  Tests run: 6
  Passed:    6
  Failed:    0

ALL CHECKS PASSED
```

### Step 8 (Bonus): Enable Auto Scaling Group

```bash
cd terraform/
terraform apply -var="enable_asg=true"
```

This replaces manual EC2 instances with an ASG (min=2, desired=2, max=4) and a CPU-based scaling policy (target: 40%).

To demonstrate scale-out:
```bash
# SSH into an ASG instance and stress the CPU
ssh -i ~/.ssh/your-key.pem ubuntu@<INSTANCE_IP>
sudo apt install -y stress
stress --cpu 2 --timeout 600

# After ~5 minutes, check for new instances
aws autoscaling describe-scaling-activities \
  --auto-scaling-group-name microservices-demo-asg \
  --region us-east-1
```

## Security Considerations

- **SSH access** restricted to a single admin IP via `my_ip` variable
- **Service ports** (5000, 5001) accessible only from the ALB security group, not the public internet
- **ECR access** uses `AmazonEC2ContainerRegistryReadOnly` (least privilege)
- **Outbound traffic** unrestricted (required for package installation, ECR pulls)
- **Image scanning** enabled on ECR repositories

## Cleanup

Remove all AWS resources:

```bash
cd terraform/
terraform destroy
```

**Cleanup confirmation:** All AWS resources (VPC, EC2/ASG, ALB, ECR, IAM, security groups) are managed by Terraform and will be completely destroyed. ECR repositories have `force_delete = true` to ensure cleanup even with existing images.

## File Structure

```
microservices-solution/
├── README.md                         # This file - architecture & deployment guide
├── servers/
│   ├── docker-compose.yml            # Local development compose file
│   ├── docker-compose.prod.yml       # Production compose file (ECR images)
│   ├── service1/
│   │   ├── Dockerfile
│   │   ├── service1.py
│   │   └── requirements.txt
│   └── service2/
│       ├── Dockerfile
│       ├── service2.py
│       └── requirements.txt
├── terraform/
│   ├── main.tf                       # Provider config, data sources
│   ├── variables.tf                  # Input variables with defaults
│   ├── outputs.tf                    # ALB DNS, ECR URIs, EC2 IPs
│   ├── vpc.tf                        # VPC, 2 public subnets, IGW, routes
│   ├── ecr.tf                        # ECR repositories with scanning
│   ├── security_groups.tf            # ALB SG + EC2 SG (least privilege)
│   ├── iam.tf                        # IAM role + instance profile for ECR
│   ├── ec2.tf                        # 2x t2.micro EC2 instances
│   ├── alb.tf                        # ALB, target groups, path-based routing
│   ├── asg.tf                        # (Bonus) Launch template, ASG, scaling
│   ├── user-data.sh                  # EC2 bootstrap: Docker + services
│   └── terraform.tfvars.example      # Example variable values
└── scripts/
    ├── verify_endpoints.sh           # Endpoint & ECR verification script
    └── push_images.sh                # Docker build & ECR push helper
```
