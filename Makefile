.PHONY: gen build test format run
DERIVED_DATA ?= build/DerivedData
APP := $(DERIVED_DATA)/Build/Products/Debug/Tartkit.app

gen:
	xcodegen generate

build: gen
	xcodebuild -quiet -project Tartkit.xcodeproj -scheme Tartkit -configuration Debug -destination 'platform=macOS,arch=arm64' -derivedDataPath "$(DERIVED_DATA)" build
	codesign --verify --strict "$(APP)"

test:
	python3 scripts/test-localization.py
	swift test --package-path Packages/TartCore

format:
	rg --files App Features Packages -g '*.swift' -0 | xargs -0 xcrun swift-format format --in-place

run: build
	@swift scripts/stop-development-app.swift
	open -gj "$(APP)"
