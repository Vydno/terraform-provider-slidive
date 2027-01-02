# The example that init, plan and demo use: make demo EXAMPLE=floodwatch
EXAMPLE    ?= shop
VERSION    := 0.1.0
OSARCH     := $(shell go env GOOS)_$(shell go env GOARCH)
MIRROR     := $(CURDIR)/.mirror
PLUGIN_DIR := $(MIRROR)/registry.terraform.io/vydno/slidive/$(VERSION)/$(OSARCH)
TFRC       := $(CURDIR)/dev.tfrc
TF         ?= terraform
export TF_CLI_CONFIG_FILE := $(TFRC)

.PHONY: build tfrc test lint generate examples demo-bundle init plan demo clean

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

# Applies the documentation examples and the three demos (shop, floodwatch,
# playcount) with the local build, the same way CI does, in a fresh temporary
# directory. In the demos every block, zone and slide must have a description and
# every arrow a label (.github/scripts/check-example.sh).
examples: build tfrc
	@set -e; tmp=$$(mktemp -d); echo "examples in $$tmp"; \
	mkdir -p $$tmp/provider $$tmp/data-sources $$tmp/shop $$tmp/floodwatch $$tmp/playcount; \
	cp examples/provider/*.tf $$tmp/provider/; \
	cp examples/data-sources/terraform.tf $$tmp/data-sources/; \
	for f in examples/data-sources/*/data-source.tf; do cp $$f $$tmp/data-sources/$$(basename $$(dirname $$f)).tf; done; \
	cp examples/shop/*.tf examples/shop/catalog.json $$tmp/shop/; \
	cp examples/floodwatch/*.tf $$tmp/floodwatch/; \
	cp examples/playcount/*.tf examples/playcount/deprecated.css $$tmp/playcount/; \
	for d in provider data-sources shop floodwatch playcount; do \
	  (cd $$tmp/$$d && $(TF) init -input=false >/dev/null && $(TF) validate && $(TF) apply -auto-approve -input=false && test -s site/index.html); \
	done; \
	.github/scripts/check-example.sh $$tmp/shop/site/spec.json $$tmp/floodwatch/site/spec.json $$tmp/playcount/site/spec.json

# The archive that a release attaches for websites, built with the local provider:
# dist/demo/slidive-demo_$(VERSION).zip.
demo-bundle: build
	TF="$(TF)" .github/scripts/demo-bundle.sh $(PLUGIN_DIR)/terraform-provider-slidive_v$(VERSION) $(VERSION) dist/demo

# A rebuilt binary has a new checksum, so the lock file is refreshed each time.
init: build tfrc
	cd examples/$(EXAMPLE) && rm -f .terraform.lock.hcl && $(TF) init -input=false -upgrade >/dev/null

plan: init
	cd examples/$(EXAMPLE) && $(TF) plan

demo: init
	cd examples/$(EXAMPLE) && $(TF) apply -auto-approve
	@echo; echo "Open: file://$(CURDIR)/examples/$(EXAMPLE)/site/index.html"

# The demo loop of the README and the product page (docs/assets/demo*), recorded
# from the shop example. `recording-check` plays the same storyboard without
# writing anything; CI runs it. Both need `recording-tools` once.
.PHONY: recording recording-check recording-tools need-node
RECORDER := tools/demo-recording

need-node:
	@command -v node >/dev/null && command -v npm >/dev/null || \
	  { echo "demo recording: Node.js 20 or newer is not on PATH, get it from https://nodejs.org"; exit 1; }

recording-tools: need-node
	cd $(RECORDER) && npm ci --no-audit --no-fund && npx --no-install playwright-core install --only-shell chromium

recording: need-node demo
	node $(RECORDER)/record.mjs --site examples/shop/site --out docs/assets

recording-check: need-node demo
	node $(RECORDER)/record.mjs --site examples/shop/site --check

clean:
	rm -rf $(MIRROR) $(TFRC) bin $(foreach e,shop floodwatch playcount,$(addprefix examples/$(e)/,site .terraform .terraform.lock.hcl terraform.tfstate* tfplan))
