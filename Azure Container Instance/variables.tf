variable "resource_group_name" {
  type        = string
  description = "Name of the resource group."
  default     = "iron-securedoc-rg"
}

variable "resource_group_location" {
  type        = string
  description = "Location of the resource group."
  default     = "southeastasia"
}

variable "container_group_name" {
  type        = string
  description = "Name of the container group."
  default     = "ironsd-container-group"
}

variable "container_name" {
  type        = string
  description = "Name of the container."
  default     = "ironsd-container"
}

variable "image" {
  type        = string
  description = "Container image to deploy, without a tag: repoName/imagename for images stored in public Docker Hub, or a fully qualified URI for other registries. Images from private registries require additional registry credentials. An image that already carries a tag or digest is used as given; image_tag must then be left unset."
  default     = "ironsoftwareofficial/ironsecuredoc"
}

variable "image_tag" {
  type        = string
  description = "The tag of the image to deploy, such as a version number. Appended to image. Unset (null), the default, deploys 2026.5.1. Must be unset when image already carries a tag or digest."
  default     = null

  validation {
    # coalesce skips "", so an empty or blank tag fails here.
    condition     = var.image_tag == null || length(trimspace(coalesce(var.image_tag, " "))) > 0
    error_message = "image_tag must not be empty."
  }
}

variable "port" {
  type        = number
  description = "Port to open on the container and its IP address."
  default     = 8080
}

variable "cpu_cores" {
  type        = number
  description = "The number of CPU cores to allocate to the container."
  default     = 1
}

variable "memory_in_gb" {
  type        = number
  description = "The amount of memory to allocate to the container in gigabytes."
  default     = 1
}

variable "restart_policy" {
  type        = string
  description = "The behavior of Azure runtime if container has stopped."
  default     = "Always"
  validation {
    condition     = contains(["Always", "Never", "OnFailure"], var.restart_policy)
    error_message = "The restart_policy must be one of the following: Always, Never, OnFailure."
  }
}

variable "ip_address_type" {
  type        = string
  description = "Public gives the container group a public IP address and DNS name, reachable by anyone on the internet. Private places it in subnet_ids, reachable only from that virtual network."
  default     = "Public"
  validation {
    condition     = contains(["Public", "Private"], var.ip_address_type)
    error_message = "ip_address_type must be Public or Private."
  }
}

variable "subnet_ids" {
  type        = list(string)
  description = "IDs of the subnets for a Private container group. The subnets must be delegated to Microsoft.ContainerInstance/containerGroups. Ignored when ip_address_type is Public."
  default     = []
}

variable "dns_name_label" {
  type        = string
  description = "DNS name label of a Public container group: the first part of <label>.<region>.azurecontainer.io. Ignored when ip_address_type is Private."
  default     = "ironsd"
}

variable "pdf_max_size_mb" {
  type        = number
  description = "The maximum size of a PDF file that can be processed by IronSecureDoc in megabytes."
  default     = 30
}

variable "request_timeout_seconds" {
  type        = number
  description = "The maximum time in seconds that IronSecureDoc will wait for a request to complete."
  default     = 5
}

variable "allowed_origins" {
  type        = string
  description = "Browser origins allowed to call the API (CORS), comma separated, for example https://app.example.com. Empty (default) allows none, which is right for server-to-server use. * or all allows any web page to call the API."
  default     = ""
}

variable "api_environment" {
  type        = string
  description = "The environment for the API."
  default     = "Production"
}

variable "license_key" {
  type        = string
  sensitive   = true
  description = "The license key for IronSecureDoc."
}