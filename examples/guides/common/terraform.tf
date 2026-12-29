# Not part of the docs: `make examples` copies the files of this directory
# next to every guide example that has no file of the same name, so each one
# applies as a complete configuration.
terraform {
  required_providers {
    slidive = {
      source = "vydno/slidive"
    }
    local = {
      source = "hashicorp/local"
    }
  }
}
