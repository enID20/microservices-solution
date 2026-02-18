# =============================================================================
# BONUS: Auto Scaling Group with Launch Template and Scaling Policy
# Enable with: terraform apply -var="enable_asg=true"
# =============================================================================

# Launch Template (replaces manual EC2 instance configuration)
resource "aws_launch_template" "main" {
  count = var.enable_asg ? 1 : 0

  name_prefix   = "${var.project_name}-lt-"
  image_id      = data.aws_ami.ubuntu.id
  instance_type = var.instance_type
  key_name      = var.key_pair_name

  iam_instance_profile {
    name = aws_iam_instance_profile.ec2_ecr.name
  }

  vpc_security_group_ids = [aws_security_group.ec2.id]

  user_data = base64encode(templatefile("${path.module}/user-data.sh", {
    aws_region        = var.aws_region
    aws_account_id    = data.aws_caller_identity.current.account_id
    ecr_repo_service1 = aws_ecr_repository.service1.repository_url
    ecr_repo_service2 = aws_ecr_repository.service2.repository_url
  }))

  block_device_mappings {
    device_name = "/dev/sda1"

    ebs {
      volume_size = 20
      volume_type = "gp3"
    }
  }

  tag_specifications {
    resource_type = "instance"

    tags = {
      Name = "${var.project_name}-asg-instance"
    }
  }

  tags = {
    Name = "${var.project_name}-launch-template"
  }
}

# Auto Scaling Group: min=2, desired=2, max=4
resource "aws_autoscaling_group" "main" {
  count = var.enable_asg ? 1 : 0

  name                = "${var.project_name}-asg"
  min_size            = 2
  desired_capacity    = 2
  max_size            = 4
  vpc_zone_identifier = aws_subnet.public[*].id

  # Attach to both target groups so ASG instances serve both services
  target_group_arns = [
    aws_lb_target_group.service1.arn,
    aws_lb_target_group.service2.arn,
  ]

  health_check_type         = "ELB"
  health_check_grace_period = 300

  launch_template {
    id      = aws_launch_template.main[0].id
    version = "$Latest"
  }

  tag {
    key                 = "Name"
    value               = "${var.project_name}-asg-instance"
    propagate_at_launch = true
  }

  tag {
    key                 = "Project"
    value               = var.project_name
    propagate_at_launch = true
  }
}

# Scale-out policy: CPU > 40% triggers scale-out
resource "aws_autoscaling_policy" "cpu_scale_out" {
  count = var.enable_asg ? 1 : 0

  name                   = "${var.project_name}-cpu-scale-out"
  autoscaling_group_name = aws_autoscaling_group.main[0].name
  policy_type            = "TargetTrackingScaling"

  target_tracking_configuration {
    predefined_metric_specification {
      predefined_metric_type = "ASGAverageCPUUtilization"
    }

    target_value = 40.0
  }
}
