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

variables {
  license_key       = "test-license-key"
  alb_ingress_cidrs = ["203.0.113.0/24"]
}

run "single_http_listener_forwards_to_target_group" {
  command = plan

  assert {
    condition     = aws_lb_listener.listener.port == 80
    error_message = "The load balancer should listen on port 80."
  }

  assert {
    condition     = aws_lb_listener.listener.protocol == "HTTP"
    error_message = "The listener on port 80 should use HTTP."
  }

  assert {
    condition     = aws_lb_listener.listener.default_action[0].type == "forward"
    error_message = "The listener should forward requests to the target group."
  }
}
