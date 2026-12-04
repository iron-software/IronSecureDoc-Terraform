mock_provider "aws" {
  mock_resource "aws_alb" {
    defaults = {
      arn      = "arn:aws:elasticloadbalancing:us-east-1:111111111111:loadbalancer/app/test/1"
      dns_name = "example-alb.us-east-1.elb.amazonaws.com"
    }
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

variables {
  license_key       = "test-license-key"
  alb_ingress_cidrs = ["203.0.113.0/24"]
}

run "https_enabled_adds_tls_listener_and_redirect" {
  command = apply

  variables {
    certificate_arn   = "arn:aws:acm:us-east-1:111122223333:certificate/example"
    alb_ingress_cidrs = ["10.1.0.0/16"]
  }

  assert {
    condition     = aws_lb_listener.https[0].port == 443 && aws_lb_listener.https[0].protocol == "HTTPS"
    error_message = "A 443 HTTPS listener should exist when a certificate is supplied."
  }

  assert {
    condition     = startswith(aws_lb_listener.https[0].ssl_policy, "ELBSecurityPolicy-TLS13-1-2-")
    error_message = "The HTTPS listener should use a TLS 1.3 security policy."
  }

  assert {
    condition     = aws_lb_listener.https[0].certificate_arn == "arn:aws:acm:us-east-1:111122223333:certificate/example"
    error_message = "The HTTPS listener should use the supplied certificate."
  }

  assert {
    condition     = aws_lb_listener.https[0].default_action[0].type == "forward"
    error_message = "The HTTPS listener should forward to the target group."
  }

  assert {
    condition     = aws_lb_listener.listener.port == 80 && aws_lb_listener.listener.default_action[0].type == "redirect"
    error_message = "The port 80 listener should redirect when HTTPS is on."
  }

  assert {
    condition     = aws_lb_listener.listener.default_action[0].redirect[0].status_code == "HTTP_301" && aws_lb_listener.listener.default_action[0].redirect[0].protocol == "HTTPS" && aws_lb_listener.listener.default_action[0].redirect[0].port == "443"
    error_message = "The redirect should be a 301 to HTTPS on port 443."
  }

  assert {
    condition     = length([for r in aws_security_group.load_balancer_security_group.ingress : r if r.from_port == 443 && toset(r.cidr_blocks) == toset(["10.1.0.0/16"])]) == 1
    error_message = "Port 443 should be opened to alb_ingress_cidrs when HTTPS is on."
  }

  assert {
    condition     = output.app_url == "https://example-alb.us-east-1.elb.amazonaws.com"
    error_message = "The URL output should use https."
  }

  assert {
    condition     = output.transport_warning == null
    error_message = "No unencrypted warning should be shown in HTTPS mode."
  }
}

run "http_only_when_certificate_empty" {
  command = apply

  assert {
    condition     = length(aws_lb_listener.https) == 0
    error_message = "There should be no HTTPS listener without a certificate."
  }

  assert {
    condition     = aws_lb_listener.listener.port == 80 && aws_lb_listener.listener.default_action[0].type == "forward"
    error_message = "The only listener should be a port 80 forward listener."
  }

  assert {
    condition     = length([for r in aws_security_group.load_balancer_security_group.ingress : r if r.from_port == 443]) == 0
    error_message = "Port 443 should not be open in HTTP mode."
  }

  assert {
    condition     = output.app_url == "http://example-alb.us-east-1.elb.amazonaws.com"
    error_message = "The URL output should use http."
  }

  assert {
    condition     = strcontains(output.transport_warning, "unencrypted")
    error_message = "HTTP mode should warn that traffic is unencrypted."
  }
}
