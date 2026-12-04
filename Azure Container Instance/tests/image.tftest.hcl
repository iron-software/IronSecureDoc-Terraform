mock_provider "azurerm" {}

variables {
  license_key = "test-license-key"
}

run "default_image_is_pinned" {
  command = plan

  assert {
    condition     = azurerm_container_group.container.container[0].image == "ironsoftwareofficial/ironsecuredoc:2026.5.1"
    error_message = "The default image must be pinned to ironsoftwareofficial/ironsecuredoc:2026.5.1."
  }
}

run "image_tag_is_appended" {
  command = plan

  variables {
    image_tag = "2024.10.1"
  }

  assert {
    condition     = azurerm_container_group.container.container[0].image == "ironsoftwareofficial/ironsecuredoc:2024.10.1"
    error_message = "image_tag must be appended to image."
  }
}

run "registry_port_is_not_a_tag" {
  command = plan

  variables {
    image     = "myregistry.example.com:5000/ironsecuredoc"
    image_tag = "2024.10.1"
  }

  assert {
    condition     = azurerm_container_group.container.container[0].image == "myregistry.example.com:5000/ironsecuredoc:2024.10.1"
    error_message = "A registry port must not be read as an image tag."
  }
}

run "tag_in_image_is_kept" {
  command = plan

  variables {
    image = "ironsoftwareofficial/ironsecuredoc:2024.10.1"
  }

  assert {
    condition     = azurerm_container_group.container.container[0].image == "ironsoftwareofficial/ironsecuredoc:2024.10.1"
    error_message = "A tag already in image must be used as given, as in v2.0.0."
  }
}

run "digest_in_image_is_kept" {
  command = plan

  variables {
    image = "ironsoftwareofficial/ironsecuredoc@sha256:0000000000000000000000000000000000000000000000000000000000000000"
  }

  assert {
    condition     = azurerm_container_group.container.container[0].image == "ironsoftwareofficial/ironsecuredoc@sha256:0000000000000000000000000000000000000000000000000000000000000000"
    error_message = "A digest in image must be used as given."
  }
}

run "empty_image_tag_is_rejected" {
  command = plan

  variables {
    image_tag = " "
  }

  expect_failures = [var.image_tag]
}

run "image_tag_with_tag_in_image_is_rejected" {
  command = plan

  variables {
    image     = "ironsoftwareofficial/ironsecuredoc:latest"
    image_tag = "2026.5.1"
  }

  expect_failures = [azurerm_container_group.container]
}

run "image_tag_with_digest_in_image_is_rejected" {
  command = plan

  variables {
    image     = "ironsoftwareofficial/ironsecuredoc@sha256:0000000000000000000000000000000000000000000000000000000000000000"
    image_tag = "2026.5.1"
  }

  expect_failures = [azurerm_container_group.container]
}
