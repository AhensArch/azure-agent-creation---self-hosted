terraform {
  required_version = ">= 1.5.0"

  required_providers {
    azurerm = {
      source  = "hashicorp/azurerm"
      version = "~> 4.0"
    }
  }
}

provider "azurerm" {
  features {}

  # Leave null to use ARM_SUBSCRIPTION_ID from the local Terraform environment.
  subscription_id = var.subscription_id

  # Sandbox accounts commonly cannot register providers; disable auto-registration
  # so Terraform uses only providers already registered in the subscription.
  resource_provider_registrations = "none"
}
