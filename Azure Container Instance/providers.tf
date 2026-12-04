terraform {
  required_version = ">= 1.7"
  required_providers {
    azurerm = {
      source  = "hashicorp/azurerm"
      version = "~>3.0"
    }
  }
  backend "local" {
    path = "terraform/state/terraform.tfstate"
  }
}
provider "azurerm" {
  features {}
}