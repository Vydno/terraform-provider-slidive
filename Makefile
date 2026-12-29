VERSION    := 0.1.0
OSARCH     := $(shell go env GOOS)_$(shell go env GOARCH)
MIRROR     := $(CURDIR)/.mirror
PLUGIN_DIR := $(MIRROR)/registry.terraform.io/vydno/slidive/$(VERSION)/$(OSARCH)
TFRC       := $(CURDIR)/dev.tfrc
TF         ?= terraform
export TF_CLI_CONFIG_FILE := $(TFRC)

.PHONY: build tfrc test lint generate examples init plan demo clean

# The provider is installed from a local filesystem mirror, so plain
# `terraform init` works without publishing it to a registry.
build:
	go build -ldflags "-X main.version=$(VERSION)" -o $(PLUGIN_DIR)/terraform-provider-slidive_v$(VERSION) .

tfrc:
	@printf 'provider_installation {\n  filesystem_mirror {\n    path    = "%s"\n    include = ["vydno/slidive"]\n  }\n  direct {\n    exclude = ["vydno/slidive"]\n  }\n}\n' "$(MIRROR)" > $(TFRC)

# Applies the example of every guide (templates/guides), each in its own fresh
# directory; the files of examples/guides/common fill in what a guide leaves out.
# Subdirectories such as publishing/s3 need a cloud account and are not applied.
examples: guide-examples
.PHONY: guide-examples
guide-examples: build tfrc
	@set -e; tmp=$$(mktemp -d); echo "guide examples in $$tmp"; \
	for g in $(filter-out common,$(notdir $(wildcard examples/guides/*))); do \
	  echo "== $$g"; mkdir $$tmp/$$g; cp examples/guides/common/*.tf $$tmp/$$g/; \
	  for f in examples/guides/$$g/*.*; do cp $$f $$tmp/$$g/; done; \
	  (cd $$tmp/$$g && $(TF) init -input=false >/dev/null && $(TF) apply -auto-approve -input=false && test -s site/index.html); \
	done

test:
	go test ./...

lint:
	golangci-lint run ./...

# Formats examples/ and regenerates docs/ (tfplugindocs). CI fails when the
# committed docs differ from the generated ones.
generate:
	cd tools && go generate ./...

# Applies the documentation examples with the local build, the same way CI
# does, in a fresh temporary directory.
examples: build tfrc
	@set -e; tmp=$$(mktemp -d); echo "examples in $$tmp"; \
	mkdir -p $$tmp/provider $$tmp/data-sources; \
	cp examples/provider/*.tf $$tmp/provider/; \
	cp examples/data-sources/terraform.tf $$tmp/data-sources/; \
	for f in examples/data-sources/*/data-source.tf; do cp $$f $$tmp/data-sources/$$(basename $$(dirname $$f)).tf; done; \
	for d in provider data-sources; do \
	  (cd $$tmp/$$d && $(TF) init -input=false >/dev/null && $(TF) apply -auto-approve -input=false && test -s site/index.html); \
	done

# A rebuilt binary has a new checksum, so the lock file is refreshed each time.
init: build tfrc
	cd examples/shop && rm -f .terraform.lock.hcl && $(TF) init -input=false -upgrade >/dev/null

plan: init
	cd examples/shop && $(TF) plan

demo: init
	cd examples/shop && $(TF) apply -auto-approve
	@echo; echo "Open: file://$(CURDIR)/examples/shop/site/index.html"

clean:
	rm -rf $(MIRROR) $(TFRC) bin examples/shop/site examples/shop/.terraform examples/shop/.terraform.lock.hcl examples/shop/terraform.tfstate* examples/shop/tfplan
