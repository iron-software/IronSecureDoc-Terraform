mock_provider "aws" {
  mock_data "aws_iam_policy_document" {
    defaults = {
      json = "{\"Version\":\"2012-10-17\",\"Statement\":[]}"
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

  mock_data "aws_availability_zones" {
    defaults = {
      names = ["zone-a", "zone-b", "zone-c", "zone-d"]
    }
  }
}

variables {
  license_key = "test-license-key"
}

run "tasks_run_in_private_subnets_without_public_ip" {
  command = plan

  assert {
    condition     = aws_ecs_service.app_service.network_configuration[0].assign_public_ip == false
    error_message = "Tasks must not receive a public IP."
  }

  assert {
    condition     = length(aws_subnet.private) == 2 && length(aws_subnet.public) == 2
    error_message = "Defaults should plan two private and two public subnets."
  }

  assert {
    condition     = alltrue([for s in aws_subnet.private : s.map_public_ip_on_launch == false])
    error_message = "Private subnets must not assign public IPs on launch."
  }
}

run "service_uses_the_private_subnets" {
  # Compares generated ids, which are only known after apply. Runs against the
  # mocked provider, so nothing is created in AWS.
  command = apply


  assert {
    condition     = toset(aws_ecs_service.app_service.network_configuration[0].subnets) == toset(aws_subnet.private[*].id)
    error_message = "The service must be placed in the private subnets only."
  }
}

run "all_resources_live_in_the_dedicated_vpc" {
  # Compares generated ids, which are only known after apply. Runs against the
  # mocked provider, so nothing is created in AWS.
  command = apply


  assert {
    condition     = aws_lb_target_group.target_group.vpc_id == aws_vpc.main.id
    error_message = "The target group must use the dedicated VPC, not a default VPC."
  }

  assert {
    condition     = alltrue([for s in concat(aws_subnet.public, aws_subnet.private) : s.vpc_id == aws_vpc.main.id])
    error_message = "All subnets must belong to the dedicated VPC."
  }

  assert {
    condition     = aws_vpc.main.cidr_block == "10.0.0.0/16"
    error_message = "The VPC CIDR should default to 10.0.0.0/16."
  }
}

run "service_security_group_only_admits_alb_on_container_port" {
  command = plan

  variables {
    container_port = 9090
  }

  assert {
    condition     = length(aws_security_group.service_security_group.ingress) == 1
    error_message = "The service security group should have exactly one ingress rule."
  }

  assert {
    condition = (
      one(aws_security_group.service_security_group.ingress).from_port == 9090 &&
      one(aws_security_group.service_security_group.ingress).to_port == 9090 &&
      one(aws_security_group.service_security_group.ingress).protocol == "tcp"
    )
    error_message = "Ingress must be limited to the container port over TCP."
  }

  assert {
    condition     = try(length(one(aws_security_group.service_security_group.ingress).cidr_blocks), 0) == 0
    error_message = "Ingress must not be open to any CIDR."
  }
}

run "service_ingress_source_is_the_alb_security_group" {
  # Compares generated ids, which are only known after apply. Runs against the
  # mocked provider, so nothing is created in AWS.
  command = apply


  assert {
    condition     = one(aws_security_group.service_security_group.ingress).security_groups == toset([aws_security_group.load_balancer_security_group.id])
    error_message = "The only ingress source must be the load balancer security group."
  }
}

run "single_nat_gateway_by_default" {
  command = plan

  assert {
    condition     = length(aws_nat_gateway.nat) == 1
    error_message = "One NAT gateway should be planned by default."
  }
}

run "nat_gateway_per_az" {
  command = plan

  variables {
    one_nat_gateway_per_az = true
    az_count               = 3
  }

  assert {
    condition     = length(aws_nat_gateway.nat) == 3
    error_message = "One NAT gateway per availability zone should be planned."
  }

  assert {
    condition     = length(aws_subnet.private) == 3 && length(aws_subnet.public) == 3
    error_message = "az_count should drive the number of subnets."
  }
}

run "alb_ingress_cidrs_default_open" {
  command = plan

  assert {
    condition = anytrue([
      for r in aws_security_group.load_balancer_security_group.ingress :
      r.from_port == 80 && r.to_port == 80 && toset(r.cidr_blocks) == toset(["0.0.0.0/0"])
    ])
    error_message = "Port 80 should be open to 0.0.0.0/0 by default."
  }
}

run "alb_ingress_cidrs_applied_to_port_80" {
  command = plan

  variables {
    alb_ingress_cidrs = ["203.0.113.0/24", "198.51.100.0/24"]
  }

  assert {
    condition     = length(aws_security_group.load_balancer_security_group.ingress) == 1
    error_message = "The load balancer security group should have a single ingress rule."
  }

  assert {
    condition = (
      one(aws_security_group.load_balancer_security_group.ingress).from_port == 80 &&
      toset(one(aws_security_group.load_balancer_security_group.ingress).cidr_blocks) == toset(["203.0.113.0/24", "198.51.100.0/24"])
    )
    error_message = "alb_ingress_cidrs must be applied to port 80 ingress."
  }
}

run "vpc_cidr_is_configurable" {
  command = plan

  variables {
    vpc_cidr = "172.20.0.0/16"
  }

  assert {
    condition     = aws_vpc.main.cidr_block == "172.20.0.0/16"
    error_message = "vpc_cidr should set the VPC CIDR block."
  }
}

run "az_count_below_two_is_rejected" {
  command = plan

  variables {
    az_count = 1
  }

  expect_failures = [var.az_count]
}

run "vpc_cidr_too_small_for_subnets_is_rejected" {
  command = plan

  variables {
    vpc_cidr = "10.0.0.0/28"
  }

  expect_failures = [var.vpc_cidr]
}

run "vpc_cidr_too_large_is_rejected" {
  command = plan

  variables {
    vpc_cidr = "10.0.0.0/8"
  }

  expect_failures = [var.vpc_cidr]
}

run "vpc_cidr_not_a_cidr_is_rejected" {
  command = plan

  variables {
    vpc_cidr = "not-a-cidr"
  }

  expect_failures = [var.vpc_cidr]
}

run "target_group_health_check_uses_ping_endpoint" {
  command = plan

  assert {
    condition     = one(aws_lb_target_group.target_group.health_check).path == "/v1/document-services/ping"
    error_message = "The health check must probe the application's ping endpoint."
  }

  assert {
    condition     = one(aws_lb_target_group.target_group.health_check).matcher == "200"
    error_message = "The health check must expect HTTP 200."
  }
}

# A /20 VPC would give /28 subnets, smaller than the /27 a load balancer needs.
run "vpc_cidr_whose_subnets_are_too_small_for_a_load_balancer_is_rejected" {
  command = plan

  variables {
    vpc_cidr = "10.0.0.0/20"
  }

  expect_failures = [var.vpc_cidr]
}

run "smallest_allowed_vpc_cidr_gives_load_balancer_sized_subnets" {
  command = plan

  variables {
    vpc_cidr = "10.0.0.0/19"
  }

  assert {
    condition = alltrue([
      for s in concat(aws_subnet.public, aws_subnet.private) : endswith(s.cidr_block, "/27")
    ])
    error_message = "A /19 VPC should produce /27 subnets."
  }
}

run "az_count_larger_than_available_zones_is_rejected" {
  command = plan

  override_data {
    target = data.aws_availability_zones.available
    values = { names = ["zone-a", "zone-b"] }
  }

  variables {
    az_count = 3
  }

  expect_failures = [data.aws_availability_zones.available]
}
