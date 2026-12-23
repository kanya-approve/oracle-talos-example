terraform {
  required_version = ">= 1.7.0"

  required_providers {
    null = {
      source = "hashicorp/null"
    }

    oci = {
      source = "oracle/oci"
    }

    talos = {
      source = "siderolabs/talos"
    }
  }
}
