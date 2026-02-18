output "alb_dns_name" {
  description = "DNS name of the Application Load Balancer"
  value       = aws_lb.main.dns_name
}

output "ecr_repository_url_service1" {
  description = "ECR repository URL for service1"
  value       = aws_ecr_repository.service1.repository_url
}

output "ecr_repository_url_service2" {
  description = "ECR repository URL for service2"
  value       = aws_ecr_repository.service2.repository_url
}

output "ec2_public_ips" {
  description = "Public IPs of EC2 instances (empty when ASG is enabled)"
  value       = aws_instance.service_host[*].public_ip
}

output "ecr_login_command" {
  description = "Command to authenticate Docker to ECR"
  value       = "aws ecr get-login-password --region ${var.aws_region} | docker login --username AWS --password-stdin ${data.aws_caller_identity.current.account_id}.dkr.ecr.${var.aws_region}.amazonaws.com"
}
