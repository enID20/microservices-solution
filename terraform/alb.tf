# Application Load Balancer
resource "aws_lb" "main" {
  name               = "${var.project_name}-alb"
  internal           = false
  load_balancer_type = "application"
  security_groups    = [aws_security_group.alb.id]
  subnets            = aws_subnet.public[*].id

  tags = {
    Name = "${var.project_name}-alb"
  }
}

# Target Group for Service 1 (port 5000)
resource "aws_lb_target_group" "service1" {
  name     = "${var.project_name}-service1-tg"
  port     = 5000
  protocol = "HTTP"
  vpc_id   = aws_vpc.main.id

  health_check {
    path                = "/health"
    port                = "5000"
    protocol            = "HTTP"
    healthy_threshold   = 2
    unhealthy_threshold = 3
    timeout             = 5
    interval            = 30
    matcher             = "200"
  }

  tags = {
    Name = "${var.project_name}-service1-tg"
  }
}

# Target Group for Service 2 (port 5001)
resource "aws_lb_target_group" "service2" {
  name     = "${var.project_name}-service2-tg"
  port     = 5001
  protocol = "HTTP"
  vpc_id   = aws_vpc.main.id

  health_check {
    path                = "/health"
    port                = "5001"
    protocol            = "HTTP"
    healthy_threshold   = 2
    unhealthy_threshold = 3
    timeout             = 5
    interval            = 30
    matcher             = "200"
  }

  tags = {
    Name = "${var.project_name}-service2-tg"
  }
}

# Target group attachments for manual EC2 instances (only when ASG is disabled)
resource "aws_lb_target_group_attachment" "service1" {
  count = var.enable_asg ? 0 : 2

  target_group_arn = aws_lb_target_group.service1.arn
  target_id        = aws_instance.service_host[count.index].id
  port             = 5000
}

resource "aws_lb_target_group_attachment" "service2" {
  count = var.enable_asg ? 0 : 2

  target_group_arn = aws_lb_target_group.service2.arn
  target_id        = aws_instance.service_host[count.index].id
  port             = 5001
}

# ALB Listener on port 80
resource "aws_lb_listener" "http" {
  load_balancer_arn = aws_lb.main.arn
  port              = 80
  protocol          = "HTTP"

  default_action {
    type = "fixed-response"

    fixed_response {
      content_type = "application/json"
      message_body = "{\"error\": \"Not Found. Use /service1 or /service2\"}"
      status_code  = "404"
    }
  }
}

# Listener rule: /service1* -> Service 1 Target Group
resource "aws_lb_listener_rule" "service1" {
  listener_arn = aws_lb_listener.http.arn
  priority     = 100

  action {
    type             = "forward"
    target_group_arn = aws_lb_target_group.service1.arn
  }

  condition {
    path_pattern {
      values = ["/service1", "/service1/*"]
    }
  }
}

# Listener rule: /service2* -> Service 2 Target Group
resource "aws_lb_listener_rule" "service2" {
  listener_arn = aws_lb_listener.http.arn
  priority     = 200

  action {
    type             = "forward"
    target_group_arn = aws_lb_target_group.service2.arn
  }

  condition {
    path_pattern {
      values = ["/service2", "/service2/*"]
    }
  }
}
