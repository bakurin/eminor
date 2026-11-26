CONFIGURATION ?= Debug
BUILD_DIR := build
APP := $(BUILD_DIR)/Build/Products/$(CONFIGURATION)/EMinor.app
SOURCES := Sources Tests App

.DEFAULT_GOAL := help
.PHONY: help project app run cli test lint format check clean

help:
	@echo "make app      build EMinor.app ($(CONFIGURATION)) into $(APP)"
	@echo "make run      build and open the app"
	@echo "make cli      build the release eminor binary into .build/release/eminor"
	@echo "make test     run the Swift package tests"
	@echo "make lint     check formatting"
	@echo "make format   format the sources in place"
	@echo "make check    lint, test and build the app"
	@echo "make clean    remove build products and the generated Xcode project"
	@echo
	@echo "Set CONFIGURATION=Release for a release app build"

project:
	xcodegen generate --quiet
	mkdir -p EMinor.xcodeproj/project.xcworkspace/xcshareddata/swiftpm
	cp Package.resolved EMinor.xcodeproj/project.xcworkspace/xcshareddata/swiftpm/Package.resolved

app: project
	xcodebuild -scheme EMinor -configuration $(CONFIGURATION) -destination 'platform=macOS,arch=$(shell uname -m)' -derivedDataPath $(BUILD_DIR) -onlyUsePackageVersionsFromResolvedFile -disableAutomaticPackageResolution -quiet build
	@echo "Built $(APP)"

run: app
	open $(APP)

cli:
	swift build -c release --product eminor

test:
	swift test

lint:
	swift format lint --strict --recursive $(SOURCES)

format:
	swift format --in-place --recursive $(SOURCES)

check: lint test app

clean:
	rm -rf $(BUILD_DIR) .build EMinor.xcodeproj
