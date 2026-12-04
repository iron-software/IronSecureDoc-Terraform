locals {
  # A tag (":tag" after the last "/") or a digest ("@sha256:...") in var.image is used as
  # given, so an image set with its tag, as v2.0.0 expected, deploys unchanged.
  image_has_ref = can(regex(":[^/]*$|@", var.image))
  image         = local.image_has_ref ? var.image : "${var.image}:${coalesce(var.image_tag, local.default_image_tag)}"

  # The version the default image is pinned to, the same as the ECS template.
  default_image_tag = "2026.5.1"

  is_public = var.ip_address_type == "Public"
}

resource "azurerm_resource_group" "rg" {
  name     = var.resource_group_name
  location = var.resource_group_location
}

resource "azurerm_container_group" "container" {
  name                = var.container_group_name
  location            = azurerm_resource_group.rg.location
  resource_group_name = azurerm_resource_group.rg.name
  ip_address_type     = var.ip_address_type
  subnet_ids          = local.is_public ? null : var.subnet_ids
  os_type             = "Linux"
  restart_policy      = var.restart_policy
  dns_name_label      = local.is_public ? var.dns_name_label : null

  container {
    name   = var.container_name
    image  = local.image
    cpu    = var.cpu_cores
    memory = var.memory_in_gb

    ports {
      port     = var.port
      protocol = "TCP"
    }

    # ALLOWED_ORIGINS is left unset when allowed_origins is empty: the API then allows no
    # browser origin.
    environment_variables = merge(
      {
        "PDF_MAX_SIZE_MB"         = var.pdf_max_size_mb
        "REQUEST_TIMEOUT_SECONDS" = var.request_timeout_seconds
        "ENVIRONMENT"             = var.api_environment
        "HTTP_PORTS"              = var.port
      },
      var.allowed_origins == "" ? {} : { "ALLOWED_ORIGINS" = var.allowed_origins },
    )

    secure_environment_variables = {
      "IronSecureDoc_LicenseKey" = var.license_key
    }
  }

  lifecycle {
    precondition {
      condition     = !(local.image_has_ref && var.image_tag != null)
      error_message = "image already has a tag or digest. Remove it from image, or unset image_tag."
    }

    precondition {
      condition     = local.is_public || length(var.subnet_ids) > 0
      error_message = "ip_address_type = \"Private\" needs at least one subnet in subnet_ids."
    }
  }
}
