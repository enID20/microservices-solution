# EC2 instances (only created when ASG is disabled)
resource "aws_instance" "service_host" {
  count = var.enable_asg ? 0 : 2

  ami                    = data.aws_ami.ubuntu.id
  instance_type          = var.instance_type
  subnet_id              = aws_subnet.public[0].id
  vpc_security_group_ids = [aws_security_group.ec2.id]
  iam_instance_profile   = aws_iam_instance_profile.ec2_ecr.name
  key_name               = var.key_pair_name

  user_data = templatefile("${path.module}/user-data.sh", {
    aws_region        = var.aws_region
    aws_account_id    = data.aws_caller_identity.current.account_id
    ecr_repo_service1 = aws_ecr_repository.service1.repository_url
    ecr_repo_service2 = aws_ecr_repository.service2.repository_url
  })

  root_block_device {
    volume_size = 20
    volume_type = "gp3"
  }

  tags = {
    Name = "${var.project_name}-instance-${count.index + 1}"
  }

  depends_on = [aws_internet_gateway.main]
}
