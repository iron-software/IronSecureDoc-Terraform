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
  license_key       = "test-license-key"
  alb_ingress_cidrs = ["203.0.113.0/24"]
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

run "alb_ingress_cidrs_rejects_the_whole_internet_by_default" {
  command = plan

  variables {
    alb_ingress_cidrs = ["0.0.0.0/0"]
  }

  expect_failures = [var.alb_ingress_cidrs]
}

run "alb_ingress_cidrs_allows_the_whole_internet_on_opt_in" {
  command = plan

  variables {
    alb_ingress_cidrs    = ["0.0.0.0/0"]
    allow_public_ingress = true
  }

  assert {
    condition     = toset(one(aws_security_group.load_balancer_security_group.ingress).cidr_blocks) == toset(["0.0.0.0/0"])
    error_message = "With allow_public_ingress, 0.0.0.0/0 should be applied to port 80."
  }
}

run "alb_ingress_cidrs_must_not_be_empty" {
  command = plan

  variables {
    alb_ingress_cidrs = []
  }

  expect_failures = [var.alb_ingress_cidrs]
}

run "alb_ingress_cidrs_rejects_ipv6" {
  command = plan

  variables {
    alb_ingress_cidrs = ["2001:db8::/32"]
  }

  expect_failures = [var.alb_ingress_cidrs]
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

run "vpc_cidr_rejects_ipv6" {
  command = plan

  variables {
    vpc_cidr = "2001:db8::/16"
  }

  expect_failures = [var.vpc_cidr]
}

run "vpc_cidr_rejects_host_bits" {
  command = plan

  variables {
    vpc_cidr = "10.0.0.5/16"
  }

  expect_failures = [var.vpc_cidr]
}

run "load_balancer_hardening_defaults" {
  command = plan

  assert {
    condition     = aws_alb.application_load_balancer.drop_invalid_header_fields == true
    error_message = "The load balancer should drop invalid header fields."
  }

  assert {
    condition     = aws_alb.application_load_balancer.internal == false
    error_message = "The load balancer should be internet-facing unless load_balancer_internal is set."
  }
}

run "load_balancer_can_be_internal" {
  command = plan

  variables {
    load_balancer_internal = true
  }

  assert {
    condition     = aws_alb.application_load_balancer.internal == true
    error_message = "load_balancer_internal should make the load balancer internal."
  }
}

run "load_balancer_egress_only_reaches_the_service" {
  # Compares generated ids, which are only known after apply. Runs against the
  # mocked provider, so nothing is created in AWS.
  command = apply

  assert {
    condition = (
      aws_vpc_security_group_egress_rule.load_balancer_to_service.security_group_id == aws_security_group.load_balancer_security_group.id &&
      aws_vpc_security_group_egress_rule.load_balancer_to_service.referenced_security_group_id == aws_security_group.service_security_group.id &&
      aws_vpc_security_group_egress_rule.load_balancer_to_service.from_port == 8080 &&
      aws_vpc_security_group_egress_rule.load_balancer_to_service.to_port == 8080 &&
      aws_vpc_security_group_egress_rule.load_balancer_to_service.ip_protocol == "tcp"
    )
    error_message = "Load balancer egress should be limited to container_port on the service security group."
  }
}

run "names_derive_from_cluster_name" {
  command = plan

  variables {
    cluster_name = "demo"
  }

  assert {
    condition     = aws_alb.application_load_balancer.name == "demo-alb" && aws_lb_target_group.target_group.name == "demo-tg"
    error_message = "Load balancer and target group names should derive from cluster_name."
  }
}

run "explicit_names_override_the_derived_ones" {
  command = plan

  variables {
    load_balancer_name = "custom-lb"
    target_group_name  = "custom-tg"
  }

  assert {
    condition     = aws_alb.application_load_balancer.name == "custom-lb" && aws_lb_target_group.target_group.name == "custom-tg"
    error_message = "Explicit names should be used as given."
  }
}

run "cluster_name_too_long_for_load_balancer_name" {
  command = plan

  variables {
    cluster_name = "a-cluster-name-of-29-chars-xx"
  }

  expect_failures = [var.cluster_name]
}

run "cluster_name_rejects_underscores" {
  command = plan

  variables {
    cluster_name = "my_cluster"
  }

  expect_failures = [var.cluster_name]
}

run "service_stops_failing_deployments" {
  command = plan

  assert {
    condition     = aws_ecs_service.app_service.deployment_circuit_breaker[0].enable && aws_ecs_service.app_service.deployment_circuit_breaker[0].rollback
    error_message = "The service should have a deployment circuit breaker with rollback."
  }
}

run "secure_container_defaults" {
  command = plan

  assert {
    condition     = !endswith(var.image, ":latest") && length(regexall(":", var.image)) > 0
    error_message = "The default image should be pinned to a version tag."
  }

  assert {
    condition     = var.container_allowed_origins == ""
    error_message = "CORS should allow no browser origins by default."
  }
}
