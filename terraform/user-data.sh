#!/bin/bash
set -ex

# Log all output for debugging
exec > >(tee /var/log/user-data.log) 2>&1
echo "=== User data script started at $(date) ==="

# Update system packages
apt-get update -y
apt-get install -y ca-certificates curl gnupg lsb-release unzip

# Install Docker (official Docker CE for Ubuntu)
install -m 0755 -d /etc/apt/keyrings
curl -fsSL https://download.docker.com/linux/ubuntu/gpg -o /etc/apt/keyrings/docker.asc
chmod a+r /etc/apt/keyrings/docker.asc

echo \
  "deb [arch=$(dpkg --print-architecture) signed-by=/etc/apt/keyrings/docker.asc] \
  https://download.docker.com/linux/ubuntu $(. /etc/os-release && echo "$VERSION_CODENAME") stable" | \
  tee /etc/apt/sources.list.d/docker.list > /dev/null

apt-get update -y
apt-get install -y docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin

# Enable and start Docker
systemctl enable docker
systemctl start docker

# Add ubuntu user to docker group
usermod -aG docker ubuntu

# Install AWS CLI v2
curl "https://awscli.amazonaws.com/awscli-exe-linux-x86_64.zip" -o "/tmp/awscliv2.zip"
unzip -q /tmp/awscliv2.zip -d /tmp
/tmp/aws/install
rm -rf /tmp/awscliv2.zip /tmp/aws

# Authenticate to ECR
aws ecr get-login-password --region ${aws_region} | \
  docker login --username AWS --password-stdin \
  ${aws_account_id}.dkr.ecr.${aws_region}.amazonaws.com

# Create application directory
mkdir -p /opt/app

# Write docker-compose.yml with ECR image URIs
cat > /opt/app/docker-compose.yml <<'EOF'
version: '3.8'

services:
  service1:
    image: ${ecr_repo_service1}:latest
    ports:
      - "5000:5000"
    environment:
      - FLASK_ENV=production
    restart: always
    logging:
      driver: json-file
      options:
        max-size: "10m"
        max-file: "3"

  service2:
    image: ${ecr_repo_service2}:latest
    ports:
      - "5001:5001"
    environment:
      - FLASK_ENV=production
    restart: always
    logging:
      driver: json-file
      options:
        max-size: "10m"
        max-file: "3"
EOF

# Pull images and start services
cd /opt/app
docker compose pull
docker compose up -d

echo "=== User data script completed at $(date) ==="
