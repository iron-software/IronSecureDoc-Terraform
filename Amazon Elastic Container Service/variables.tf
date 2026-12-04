variable "aws_region" {
  description = "AWS region"
  default     = "ap-southeast-1"
}

variable "load_balancer_name" {
  description = "Name of the load balancer"
  default     = "load-balancer-dev"
}

variable "target_group_name" {
  description = "Name of the target group"
  default     = "target-group-dev"
}

variable "cluster_name" {
  description = "Name of the ECS cluster. Also prefixes the task execution role name, so it must be at most 54 characters"
  default     = "app-cluster"

  validation {
    condition     = length(var.cluster_name) <= 54
    error_message = "cluster_name must be at most 54 characters: the task execution role is named \"<cluster_name>-task-exec\" and IAM role names are limited to 64."
  }
}

variable "task_family" {
  description = "Name of the ECS task family"
  default     = "app-first-task"
}

variable "image" {
  description = "Docker image"
  default     = "ironsoftwareofficial/ironsecuredoc"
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
  description = "Allowed origins for the container. Use comma separated values, or `all` for all origins"
  default     = "all"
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
    condition     = can(cidrhost(var.vpc_cidr, 0)) && try(tonumber(split("/", var.vpc_cidr)[1]) >= 16 && tonumber(split("/", var.vpc_cidr)[1]) <= 19, false)
    error_message = "vpc_cidr must be a valid IPv4 CIDR block with a prefix length between /16 and /19 (for example 10.0.0.0/16). Subnets are 8 bits smaller than the VPC, and a load balancer subnet must be at least /27."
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
  description = "CIDR ranges allowed to reach the load balancer on port 80 (and 443 when certificate_arn is set). Defaults to the whole internet; restrict it to keep the API internal or allow-listed"
  type        = list(string)
  default     = ["0.0.0.0/0"]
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
