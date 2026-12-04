mock_provider "azurerm" {}

variables {
  license_key = "test-license-key"
}

run "default_allows_no_browser_origins" {
  command = plan

  assert {
    condition     = !contains(keys(azurerm_container_group.container.container[0].environment_variables), "ALLOWED_ORIGINS")
    error_message = "By default ALLOWED_ORIGINS must not be set, so no browser origin is allowed."
  }
}

run "allowed_origins_is_passed" {
  command = plan

  variables {
    allowed_origins = "https://app.example.com"
  }

  assert {
    condition     = azurerm_container_group.container.container[0].environment_variables["ALLOWED_ORIGINS"] == "https://app.example.com"
    error_message = "allowed_origins must be passed to the container as ALLOWED_ORIGINS."
  }
}

run "default_is_public" {
  command = plan

  assert {
    condition     = azurerm_container_group.container.ip_address_type == "Public" && azurerm_container_group.container.dns_name_label == "ironsd"
    error_message = "By default the container group must be public with the dns_name_label."
  }

  assert {
    condition     = length(coalesce(azurerm_container_group.container.subnet_ids, [])) == 0
    error_message = "A public container group must not be placed in a subnet."
  }
}

run "private_uses_subnet" {
  command = plan

  variables {
    ip_address_type = "Private"
    subnet_ids      = ["/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/net-rg/providers/Microsoft.Network/virtualNetworks/vnet/subnets/aci"]
  }

  assert {
    condition     = azurerm_container_group.container.ip_address_type == "Private"
    error_message = "ip_address_type must be passed to the container group."
  }

  assert {
    condition     = toset(azurerm_container_group.container.subnet_ids) == toset(["/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/net-rg/providers/Microsoft.Network/virtualNetworks/vnet/subnets/aci"])
    error_message = "subnet_ids must be passed to the container group."
  }

  assert {
    condition     = azurerm_container_group.container.dns_name_label == null
    error_message = "A private container group has no public DNS name."
  }
}

run "private_without_subnet_is_rejected" {
  command = plan

  variables {
    ip_address_type = "Private"
  }

  expect_failures = [azurerm_container_group.container]
}

run "unknown_ip_address_type_is_rejected" {
  command = plan

  variables {
    ip_address_type = "None"
  }

  expect_failures = [var.ip_address_type]
}
