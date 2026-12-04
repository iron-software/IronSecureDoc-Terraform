# main.tf
provider "aws" {
  region = var.aws_region
}

resource "aws_iam_role" "ecsTaskExecutionRole" {
  name_prefix        = "${var.cluster_name}-exec-"
  assume_role_policy = data.aws_iam_policy_document.assume_role_policy.json
}

data "aws_iam_policy_document" "assume_role_policy" {
  statement {
    actions = ["sts:AssumeRole"]

    principals {
      type        = "Service"
      identifiers = ["ecs-tasks.amazonaws.com"]
    }
  }
}

resource "aws_iam_role_policy_attachment" "ecsTaskExecutionRole_policy" {
  role       = aws_iam_role.ecsTaskExecutionRole.name
  policy_arn = "arn:aws:iam::aws:policy/service-role/AmazonECSTaskExecutionRolePolicy"
}

locals {
  create_license_secret = var.license_key != ""
  license_secret_arn    = local.create_license_secret ? aws_secretsmanager_secret.license[0].arn : var.license_key_secret_arn
}

resource "aws_secretsmanager_secret" "license" {
  count                   = local.create_license_secret ? 1 : 0
  name_prefix             = "${var.cluster_name}-license-key-"
  recovery_window_in_days = 7
}

resource "aws_secretsmanager_secret_version" "license" {
  count         = local.create_license_secret ? 1 : 0
  secret_id     = aws_secretsmanager_secret.license[0].id
  secret_string = var.license_key
}

# Lets the task execution role read the license key secret, and nothing else.
resource "aws_iam_role_policy" "license_secret_access" {
  name = "license-key-access"
  role = aws_iam_role.ecsTaskExecutionRole.id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = concat(
      [{
        Effect   = "Allow"
        Action   = "secretsmanager:GetSecretValue"
        Resource = local.license_secret_arn
      }],
      var.license_key_kms_key_arn == "" ? [] : [{
        Effect   = "Allow"
        Action   = "kms:Decrypt"
        Resource = var.license_key_kms_key_arn
      }]
    )
  })
}

resource "aws_security_group" "load_balancer_security_group" {
  vpc_id = aws_vpc.main.id

  ingress {
    from_port   = 80
    to_port     = 80
    protocol    = "tcp"
    cidr_blocks = var.alb_ingress_cidrs
  }

  dynamic "ingress" {
    for_each = local.https_enabled ? [1] : []
    content {
      from_port   = 443
      to_port     = 443
      protocol    = "tcp"
      cidr_blocks = var.alb_ingress_cidrs
    }
  }
}

# The load balancer only needs to reach the tasks. A separate rule avoids a
# cycle between the two security groups.
resource "aws_vpc_security_group_egress_rule" "load_balancer_to_service" {
  security_group_id            = aws_security_group.load_balancer_security_group.id
  referenced_security_group_id = aws_security_group.service_security_group.id
  ip_protocol                  = "tcp"
  from_port                    = var.container_port
  to_port                      = var.container_port
}

locals {
  load_balancer_name = coalesce(var.load_balancer_name, "${var.cluster_name}-alb")
  target_group_name  = coalesce(var.target_group_name, "${var.cluster_name}-tg")
}

resource "aws_alb" "application_load_balancer" {
  name                       = local.load_balancer_name
  internal                   = var.load_balancer_internal
  load_balancer_type         = "application"
  subnets                    = aws_subnet.public[*].id
  security_groups            = [aws_security_group.load_balancer_security_group.id]
  drop_invalid_header_fields = true
}

resource "aws_lb_target_group" "target_group" {
  name        = local.target_group_name
  port        = 80
  protocol    = "HTTP"
  target_type = "ip"
  vpc_id      = aws_vpc.main.id

  health_check {
    path    = "/v1/document-services/ping"
    matcher = "200"
  }
}

locals {
  https_enabled = var.certificate_arn != ""
  app_scheme    = local.https_enabled ? "https" : "http"
}

resource "aws_lb_listener" "listener" {
  load_balancer_arn = aws_alb.application_load_balancer.arn
  port              = "80"
  protocol          = "HTTP"

  default_action {
    type             = local.https_enabled ? "redirect" : "forward"
    target_group_arn = local.https_enabled ? null : aws_lb_target_group.target_group.arn

    dynamic "redirect" {
      for_each = local.https_enabled ? [1] : []
      content {
        port        = "443"
        protocol    = "HTTPS"
        status_code = "HTTP_301"
      }
    }
  }
}

resource "aws_lb_listener" "https" {
  count = local.https_enabled ? 1 : 0

  load_balancer_arn = aws_alb.application_load_balancer.arn
  port              = "443"
  protocol          = "HTTPS"
  ssl_policy        = "ELBSecurityPolicy-TLS13-1-2-2021-06"
  certificate_arn   = var.certificate_arn

  default_action {
    type             = "forward"
    target_group_arn = aws_lb_target_group.target_group.arn
  }
}

resource "aws_ecs_cluster" "my_cluster" {
  name = var.cluster_name
}

resource "aws_cloudwatch_log_group" "app" {
  name              = "/ecs/${var.cluster_name}/${var.task_family}"
  retention_in_days = var.log_retention_days
}

resource "aws_ecs_task_definition" "app_task" {
  family = var.task_family
  container_definitions = jsonencode([
    {
      name      = var.task_family
      image     = var.image
      essential = true
      memory    = var.container_memory
      cpu       = var.container_cpu
      portMappings = [
        {
          containerPort = var.container_port
          hostPort      = var.container_port
        }
      ]
      environment = [
        { name = "PDF_MAX_SIZE_MB", value = tostring(var.container_pdf_max_size_mb) },
        { name = "REQUEST_TIMEOUT_SECONDS", value = tostring(var.container_request_timeout_seconds) },
        { name = "ALLOWED_ORIGINS", value = var.container_allowed_origins },
        { name = "ENVIRONMENT", value = var.container_environment },
        { name = "HTTP_PORTS", value = tostring(var.container_port) }
      ]
      secrets = [
        { name = "IronSecureDoc_LicenseKey", valueFrom = local.license_secret_arn }
      ]
      logConfiguration = {
        logDriver = "awslogs"
        options = {
          awslogs-group         = aws_cloudwatch_log_group.app.name
          awslogs-region        = var.aws_region
          awslogs-stream-prefix = var.task_family
        }
      }
    }
  ])
  requires_compatibilities = ["FARGATE"]
  network_mode             = "awsvpc"
  memory                   = var.container_memory
  cpu                      = var.container_cpu
  execution_role_arn       = aws_iam_role.ecsTaskExecutionRole.arn
}

resource "aws_ecs_service" "app_service" {
  name            = var.service_name
  cluster         = aws_ecs_cluster.my_cluster.id
  task_definition = aws_ecs_task_definition.app_task.arn
  launch_type     = "FARGATE"
  desired_count   = var.service_desired_count

  load_balancer {
    target_group_arn = aws_lb_target_group.target_group.arn
    container_name   = aws_ecs_task_definition.app_task.family
    container_port   = var.container_port
  }

  network_configuration {
    subnets          = aws_subnet.private[*].id
    assign_public_ip = false
    security_groups  = [aws_security_group.service_security_group.id]
  }

  # Stop replacing tasks that never become healthy (for example a wrong
  # license key) instead of restarting them forever.
  deployment_circuit_breaker {
    enable   = true
    rollback = true
  }

  # The service must not start tasks before the load balancer can route to
  # the target group, the execution role can read the license key, and the
  # secret has a value.
  depends_on = [
    aws_lb_listener.listener,
    aws_lb_listener.https,
    aws_iam_role_policy.license_secret_access,
    aws_iam_role_policy_attachment.ecsTaskExecutionRole_policy,
    aws_secretsmanager_secret_version.license,
  ]
}

resource "aws_security_group" "service_security_group" {
  vpc_id = aws_vpc.main.id

  ingress {
    from_port       = var.container_port
    to_port         = var.container_port
    protocol        = "tcp"
    security_groups = [aws_security_group.load_balancer_security_group.id]
  }

  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }
}