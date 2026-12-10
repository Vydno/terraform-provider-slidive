# Not part of the docs: lets `make examples` apply all data source examples
# together as one configuration.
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
