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

  mock_resource "aws_alb" {
    defaults = { arn = "arn:aws:elasticloadbalancing:us-east-1:111111111111:loadbalancer/app/test/1" }
  }

  mock_resource "aws_lb_target_group" {
    defaults = { arn = "arn:aws:elasticloadbalancing:us-east-1:111111111111:targetgroup/test/1" }
  }

  mock_resource "aws_iam_role" {
    defaults = { arn = "arn:aws:iam::111111111111:role/test" }
  }

  mock_resource "aws_ecs_task_definition" {
    defaults = { arn = "arn:aws:ecs:us-east-1:111111111111:task-definition/test:1" }
  }

  mock_resource "aws_secretsmanager_secret" {
    defaults = { arn = "arn:aws:secretsmanager:us-east-1:111111111111:secret:created-by-template-AbCdEf" }
  }
}

variables {
  alb_ingress_cidrs = ["203.0.113.0/24"]
}

run "secret_arn_is_injected_via_secrets_not_environment" {
  command = plan

  variables {
    license_key_secret_arn = "arn:aws:secretsmanager:us-east-1:111111111111:secret:supplied-AbCdEf"
  }

  assert {
    condition = !contains(
      [for e in jsondecode(aws_ecs_task_definition.app_task.container_definitions)[0].environment : e.name],
      "IronSecureDoc_LicenseKey"
    )
    error_message = "The license key must not be an environment entry."
  }

  assert {
    condition = [
      for s in jsondecode(aws_ecs_task_definition.app_task.container_definitions)[0].secrets : s.valueFrom
      if s.name == "IronSecureDoc_LicenseKey"
    ] == ["arn:aws:secretsmanager:us-east-1:111111111111:secret:supplied-AbCdEf"]
    error_message = "The secrets entry must point at the supplied secret ARN."
  }

  assert {
    condition     = length(aws_secretsmanager_secret.license) == 0
    error_message = "No secret should be created when an ARN is supplied."
  }

  assert {
    condition = [
      for st in jsondecode(aws_iam_role_policy.license_secret_access.policy).Statement : st.Resource
      if st.Action == "secretsmanager:GetSecretValue"
    ] == ["arn:aws:secretsmanager:us-east-1:111111111111:secret:supplied-AbCdEf"]
    error_message = "GetSecretValue must be granted on exactly the supplied secret."
  }

  assert {
    condition     = length([for st in jsondecode(aws_iam_role_policy.license_secret_access.policy).Statement : st if st.Action == "kms:Decrypt"]) == 0
    error_message = "kms:Decrypt must not be granted when no KMS key is set."
  }
}

run "license_key_creates_secret_and_uses_its_arn" {
  command = apply

  variables {
    license_key = "test-license-key"
  }

  assert {
    condition     = length(aws_secretsmanager_secret.license) == 1
    error_message = "A secret should be created from license_key."
  }

  assert {
    condition     = aws_secretsmanager_secret.license[0].recovery_window_in_days == 7
    error_message = "The created secret should keep a 7 day recovery window."
  }

  assert {
    condition = [
      for s in jsondecode(aws_ecs_task_definition.app_task.container_definitions)[0].secrets : s.valueFrom
      if s.name == "IronSecureDoc_LicenseKey"
    ] == [aws_secretsmanager_secret.license[0].arn]
    error_message = "The secrets entry must point at the created secret."
  }

  assert {
    condition = [
      for st in jsondecode(aws_iam_role_policy.license_secret_access.policy).Statement : st.Resource
      if st.Action == "secretsmanager:GetSecretValue"
    ] == [aws_secretsmanager_secret.license[0].arn]
    error_message = "GetSecretValue must be granted on exactly the created secret."
  }

  assert {
    condition     = !strcontains(aws_ecs_task_definition.app_task.container_definitions, "test-license-key")
    error_message = "The key value must not appear in the task definition."
  }
}

run "kms_decrypt_scoped_to_supplied_key" {
  command = plan

  variables {
    license_key_secret_arn  = "arn:aws:secretsmanager:us-east-1:111111111111:secret:supplied-AbCdEf"
    license_key_kms_key_arn = "arn:aws:kms:us-east-1:111111111111:key/11111111-2222-3333-4444-555555555555"
  }

  assert {
    condition = [
      for st in jsondecode(aws_iam_role_policy.license_secret_access.policy).Statement : st.Resource
      if st.Action == "kms:Decrypt"
    ] == ["arn:aws:kms:us-east-1:111111111111:key/11111111-2222-3333-4444-555555555555"]
    error_message = "kms:Decrypt must be granted on exactly the supplied key."
  }
}

run "both_license_inputs_rejected" {
  command = plan

  variables {
    license_key            = "test-license-key"
    license_key_secret_arn = "arn:aws:secretsmanager:us-east-1:111111111111:secret:supplied-AbCdEf"
  }

  expect_failures = [var.license_key_secret_arn]
}

run "neither_license_input_rejected" {
  command = plan

  expect_failures = [var.license_key_secret_arn]
}

run "execution_role_name_is_prefixed_with_cluster_name" {
  command = plan

  variables {
    license_key  = "test-license-key"
    cluster_name = "demo"
  }

  assert {
    condition     = aws_iam_role.ecsTaskExecutionRole.name_prefix == "demo-exec-"
    error_message = "The execution role should use a name prefix derived from cluster_name, so stacks in other regions get distinct role names."
  }
}

run "container_gets_no_aws_credentials" {
  command = plan

  variables {
    license_key = "test-license-key"
  }

  assert {
    condition     = aws_ecs_task_definition.app_task.task_role_arn == null
    error_message = "The task must not have a task role: the container needs no AWS credentials."
  }
}

run "license_key_secret_arn_must_be_a_full_secret_arn" {
  command = plan

  variables {
    license_key            = ""
    license_key_secret_arn = "my-license-secret"
  }

  expect_failures = [var.license_key_secret_arn]
}

run "license_key_secret_arn_without_random_suffix_is_rejected" {
  command = plan

  variables {
    license_key            = ""
    license_key_secret_arn = "arn:aws:secretsmanager:us-east-1:111111111111:secret:supplied"
  }

  expect_failures = [var.license_key_secret_arn]
}
