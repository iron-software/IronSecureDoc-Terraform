variable "aws_region" {
  description = "AWS region"
  default     = "ap-southeast-1"
}

variable "load_balancer_name" {
  description = "Name of the load balancer. Defaults to \"<cluster_name>-alb\""
  type        = string
  default     = null
}

variable "target_group_name" {
  description = "Name of the target group. Defaults to \"<cluster_name>-tg\""
  type        = string
  default     = null
}

variable "cluster_name" {
  description = "Name of the ECS cluster. Also names the load balancer, target group, task execution role, log group and license secret, so use a different value for each stack in the same account. Letters, digits and hyphens, at most 28 characters"
  type        = string
  default     = "app-cluster"

  validation {
    condition     = length(var.cluster_name) <= 28 && can(regex("^[A-Za-z0-9]([A-Za-z0-9-]*[A-Za-z0-9])?$", var.cluster_name))
    error_message = "cluster_name must be 1 to 28 letters, digits or hyphens, and must not start or end with a hyphen: it also names the load balancer (\"<cluster_name>-alb\"), whose name is limited to 32 characters."
  }
}

variable "task_family" {
  description = "Name of the ECS task family"
  default     = "app-first-task"
}

variable "image" {
  description = "Docker image, pinned to a version tag (or a digest, image@sha256:...). Avoid :latest so deployments are reproducible"
  default     = "ironsoftwareofficial/ironsecuredoc:2026.5.1"
}

variable "container_port" {
  description = "Port to expose"
  default     = 8080
}

variable "container_cpu" {
  description = "CPU units for the container (in MiB, 1024 CPU units = 1 vCPU core). Recommended to set at least 256 CPU units"
  default     = 512
}

variable "container_memory" {
  description = "Memory for the container (in MiB). Recommended to set at least 512MB"
  default     = 1024
}

variable "container_pdf_max_size_mb" {
  description = "Maximum size of PDF file in MB"
  default     = 30
}

variable "container_request_timeout_seconds" {
  description = "Request timeout in seconds"
  default     = 10
}

variable "container_allowed_origins" {
  description = "Browser origins allowed to call the API (CORS), comma separated, for example https://app.example.com. Empty (default) allows none, which is right for server-to-server use. `all` allows any web page to call the API"
  default     = ""
}

variable "container_environment" {
  description = "Environment for the container. Including Development, Staging, and Production."
  default     = "Production"
}

variable "license_key" {
  description = "License key for the IronSecureDoc. Optional shortcut: the template stores it in a Secrets Manager secret, which means the key is kept in Terraform state. Prefer license_key_secret_arn for production. Set exactly one of license_key and license_key_secret_arn"
  type        = string
  default     = ""
  sensitive   = true
}

variable "license_key_secret_arn" {
  description = "ARN of an existing AWS Secrets Manager secret holding the license key as a plain string. Recommended: the key never passes through Terraform. Set exactly one of license_key and license_key_secret_arn"
  type        = string
  default     = ""

  validation {
    condition     = (var.license_key != "") != (var.license_key_secret_arn != "")
    error_message = "Set exactly one of license_key and license_key_secret_arn (not both, not neither)."
  }

  validation {
    condition     = var.license_key_secret_arn == "" || can(regex("^arn:aws[a-z-]*:secretsmanager:[a-z0-9-]+:[0-9]{12}:secret:.+-[A-Za-z0-9]{6}$", var.license_key_secret_arn))
    error_message = "license_key_secret_arn must be the full secret ARN, including the 6-character suffix Secrets Manager adds (for example arn:aws:secretsmanager:us-east-1:123456789012:secret:ironsecuredoc-license-AbCdEf). The task execution role is granted access to exactly this ARN."
  }
}

variable "license_key_kms_key_arn" {
  description = "ARN of the customer-managed KMS key that encrypts the license key secret. When set, the task execution role is also allowed to kms:Decrypt with that key. Leave empty when the secret uses the default aws/secretsmanager key"
  type        = string
  default     = ""
}

variable "service_name" {
  description = "Name of the ECS service"
  default     = "app-service"
}

variable "service_desired_count" {
  description = "Number of containers to run in the service"
  default     = 1
}

variable "vpc_cidr" {
  description = "CIDR block of the dedicated VPC created by this template. Choose a range that does not overlap with networks you peer or connect to via VPN. Each subnet takes 8 more prefix bits than the VPC (/24 subnets for the default /16). Allowed range: /16 to /19"
  type        = string
  default     = "10.0.0.0/16"

  validation {
    condition     = can(regex("^[0-9]+\\.[0-9]+\\.[0-9]+\\.[0-9]+/[0-9]+$", var.vpc_cidr)) && try(cidrsubnet(var.vpc_cidr, 0, 0) == var.vpc_cidr, false) && try(tonumber(split("/", var.vpc_cidr)[1]) >= 16 && tonumber(split("/", var.vpc_cidr)[1]) <= 19, false)
    error_message = "vpc_cidr must be an IPv4 network address with a prefix length between /16 and /19 (for example 10.0.0.0/16, not 10.0.0.5/16). Subnets are 8 bits smaller than the VPC, and a load balancer subnet must be at least /27."
  }
}

variable "az_count" {
  description = "Number of availability zones to spread subnets across. Must be at least 2 because an application load balancer needs two zones"
  type        = number
  default     = 2

  validation {
    condition     = var.az_count >= 2
    error_message = "az_count must be at least 2: an application load balancer requires subnets in two availability zones."
  }
}

variable "one_nat_gateway_per_az" {
  description = "When false (default) a single NAT gateway serves all private subnets (cheapest). When true, one NAT gateway is created per availability zone so losing a zone does not cut outbound traffic for tasks in the others"
  type        = bool
  default     = false
}

variable "alb_ingress_cidrs" {
  description = "Required. IPv4 CIDR ranges allowed to reach the load balancer on port 80 (and 443 when certificate_arn is set), for example your office or VPN range. The API has no authentication of its own, so keep this list as small as possible. 0.0.0.0/0 is refused unless allow_public_ingress is true"
  type        = list(string)

  validation {
    condition     = length(var.alb_ingress_cidrs) > 0 && alltrue([for c in var.alb_ingress_cidrs : can(regex("^[0-9]+\\.[0-9]+\\.[0-9]+\\.[0-9]+/[0-9]+$", c)) && can(cidrhost(c, 0))])
    error_message = "alb_ingress_cidrs must list at least one IPv4 CIDR range, for example [\"203.0.113.0/24\"]."
  }

  validation {
    condition     = var.allow_public_ingress || !anytrue([for c in var.alb_ingress_cidrs : endswith(c, "/0")])
    error_message = "alb_ingress_cidrs opens the API to the whole internet. The API has no authentication of its own, so restrict it to your own ranges, or set allow_public_ingress = true to accept that."
  }
}

variable "allow_public_ingress" {
  description = "Set to true to allow 0.0.0.0/0 in alb_ingress_cidrs, which lets anyone on the internet call the API. Only do this behind your own authentication layer (for example AWS WAF or an API gateway) or for a short-lived test"
  type        = bool
  default     = false
}

variable "load_balancer_internal" {
  description = "When true, the load balancer gets private IPs only and can be reached only from inside the VPC or networks connected to it (peering, VPN, Direct Connect)"
  type        = bool
  default     = false
}

variable "certificate_arn" {
  description = "ARN of an ACM certificate (issued in the same region) to enable HTTPS on the load balancer. Leave empty for HTTP only, which sends traffic unencrypted"
  type        = string
  default     = ""
}

variable "log_retention_days" {
  description = "Number of days to keep the container logs in CloudWatch Logs"
  type        = number
  default     = 30
}
