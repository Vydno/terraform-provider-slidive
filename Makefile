VERSION    := 0.1.0
OSARCH     := $(shell go env GOOS)_$(shell go env GOARCH)
MIRROR     := $(CURDIR)/.mirror
PLUGIN_DIR := $(MIRROR)/registry.terraform.io/slidive/slidive/$(VERSION)/$(OSARCH)
TFRC       := $(CURDIR)/dev.tfrc
TF         ?= terraform
export TF_CLI_CONFIG_FILE := $(TFRC)

.PHONY: build tfrc test plan demo clean

# The provider is installed from a local filesystem mirror, so plain
# `terraform init` works without publishing it to a registry.
build:
	go build -ldflags "-X main.version=$(VERSION)" -o $(PLUGIN_DIR)/terraform-provider-slidive_v$(VERSION) .

tfrc:
	@printf 'provider_installation {\n  filesystem_mirror {\n    path    = "%s"\n    include = ["slidive/slidive"]\n  }\n  direct {\n    exclude = ["slidive/slidive"]\n  }\n}\n' "$(MIRROR)" > $(TFRC)

test:
	go test ./...

# A rebuilt binary has a new checksum, so the lock file is refreshed each time.
init: build tfrc
	cd example && rm -f .terraform.lock.hcl && $(TF) init -input=false -upgrade >/dev/null

plan: init
	cd example && $(TF) plan

demo: init
	cd example && $(TF) apply -auto-approve
	@echo; echo "Open: file://$(CURDIR)/example/site/index.html"

clean:
	rm -rf $(MIRROR) $(TFRC) bin example/site example/.terraform example/.terraform.lock.hcl example/terraform.tfstate* example/tfplan
