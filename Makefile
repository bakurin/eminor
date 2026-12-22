CONFIGURATION ?= Debug
BUILD_DIR := build
APP = $(BUILD_DIR)/Build/Products/$(CONFIGURATION)/EMinor.app
INSTALL_DIR ?= /Applications
SITE_PORT ?= 4173
BUNDLE_ID := app.eminor.EMinor
SOURCES := Sources Tests App Design

.DEFAULT_GOAL := help
.PHONY: help project app run install cli icons site-images site test test-strict lint format check clean

help:
	@echo "make app      build EMinor.app ($(CONFIGURATION)) into $(APP)"
	@echo "make run      build and open the app"
	@echo "make install  build a Release app, quit the running one, install it into $(INSTALL_DIR) and open it"
	@echo "make cli      build the release eminor binary into .build/release/eminor"
	@echo "make icons    render the app icon and the menu-bar icon into App/Assets.xcassets"
	@echo "make site-images  render the website's images from the screenshot and the app icon"
	@echo "make site     serve the website locally on http://127.0.0.1:$(SITE_PORT)"
	@echo "make test     run the Swift package tests"
	@echo "make test-strict  run the tests on a one-thread concurrency pool"
	@echo "make lint     check formatting"
	@echo "make format   format the sources in place"
	@echo "make check    lint, test and build the app"
	@echo "make clean    remove build products and the generated Xcode project"
	@echo
	@echo "Set CONFIGURATION=Release for a release app build, INSTALL_DIR to install elsewhere, SITE_PORT for another preview port"

project:
	xcodegen generate --quiet
	mkdir -p EMinor.xcodeproj/project.xcworkspace/xcshareddata/swiftpm
	cp Package.resolved EMinor.xcodeproj/project.xcworkspace/xcshareddata/swiftpm/Package.resolved

app: project
	xcodebuild -scheme EMinor -configuration $(CONFIGURATION) -destination 'platform=macOS,arch=$(shell uname -m)' -derivedDataPath $(BUILD_DIR) -onlyUsePackageVersionsFromResolvedFile -disableAutomaticPackageResolution -quiet build
	@echo "Built $(APP)"

run: app
	open $(APP)

# Quit through Apple Events, not a signal, so the app saves the open note first
install: CONFIGURATION = Release
install: app
	@osascript -e 'try' -e 'if application id "$(BUNDLE_ID)" is running then tell application id "$(BUNDLE_ID)" to quit' -e 'end try'
	@for i in $$(seq 50); do pgrep -qx EMinor || exit 0; sleep 0.2; done; echo "EMinor did not quit; quit it from its menu and retry" >&2; exit 1
	mkdir -p "$(INSTALL_DIR)/EMinor.app"
	rsync -a --delete "$(APP)/" "$(INSTALL_DIR)/EMinor.app/"
	open "$(INSTALL_DIR)/EMinor.app"
	@echo "Installed $(INSTALL_DIR)/EMinor.app"

cli:
	swift build -c release --product eminor

icons:
	swift Design/render-icons.swift App/Assets.xcassets

site-images:
	sh site/render-images.sh

# Static preview only: Cloudflare's _headers, 404 page and redirects apply after deploying
site:
	python3 -m http.server $(SITE_PORT) --bind 127.0.0.1 --directory site/public

test:
	swift test

# With one pool thread, a test or a code path that blocks a pool thread hangs here on every machine
test-strict:
	LIBDISPATCH_COOPERATIVE_POOL_STRICT=1 swift test

lint:
	swift format lint --strict --recursive $(SOURCES)

format:
	swift format --in-place --recursive $(SOURCES)

check: lint test app

clean:
	rm -rf $(BUILD_DIR) .build EMinor.xcodeproj
