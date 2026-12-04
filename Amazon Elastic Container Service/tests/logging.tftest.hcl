mock_provider "aws" {
  mock_data "aws_iam_policy_document" {
    defaults = {
      json = "{\"Version\":\"2012-10-17\",\"Statement\":[]}"
    }
  }

  mock_data "aws_availability_zones" {
    defaults = {
      names = ["zone-a", "zone-b", "zone-c", "zone-d"]
    }
  }
}

# A supplied secret ARN keeps the container definition known at plan time.
variables {
  license_key_secret_arn = "arn:aws:secretsmanager:us-east-1:111111111111:secret:supplied-AbCdEf"
  alb_ingress_cidrs      = ["203.0.113.0/24"]
}

run "container_logs_go_to_a_cloudwatch_log_group" {
  command = plan

  assert {
    condition     = jsondecode(aws_ecs_task_definition.app_task.container_definitions)[0].logConfiguration.logDriver == "awslogs"
    error_message = "The container should use the awslogs driver."
  }

  assert {
    condition     = jsondecode(aws_ecs_task_definition.app_task.container_definitions)[0].logConfiguration.options["awslogs-group"] == aws_cloudwatch_log_group.app.name
    error_message = "The container should log to the template's log group."
  }

  assert {
    condition     = jsondecode(aws_ecs_task_definition.app_task.container_definitions)[0].logConfiguration.options["awslogs-region"] == var.aws_region
    error_message = "The log driver should use the deployment region."
  }

  assert {
    condition     = aws_cloudwatch_log_group.app.retention_in_days == 30
    error_message = "Logs should be kept for 30 days by default."
  }
}

run "log_retention_is_configurable" {
  command = plan

  variables {
    log_retention_days = 7
  }

  assert {
    condition     = aws_cloudwatch_log_group.app.retention_in_days == 7
    error_message = "log_retention_days should set the log group retention."
  }
}
