PROJECT := Sundial.xcodeproj
DERIVED := build/DerivedData
PRODUCTS := $(DERIVED)/Build/Products/Debug
APP := $(PRODUCTS)/Sundial.app
XCODEBUILD := xcodebuild -project $(PROJECT) -configuration Debug \
	-derivedDataPath $(DERIVED) -allowProvisioningUpdates

.PHONY: generate build test test-live snapshots check-layout lint format run install icon ci

# xcodegen lists source files at generation time, so new files need a fresh project.
generate:
	xcodegen generate --quiet

# A Debug build registers its widget, which the widget gallery would then offer beside the
# installed one.
build: generate
	$(XCODEBUILD) -scheme Sundial build
	-pluginkit -r "$(APP)/Contents/PlugIns/SundialWidget.appex"

# Hermetic: never starts claude or codex.
test: generate
	$(XCODEBUILD) -scheme Sundial test
	-pluginkit -r "$(APP)/Contents/PlugIns/SundialWidget.appex"

# Starts the real claude and codex, logout included, against new empty homes under $TMPDIR.
test-live: generate
	TEST_RUNNER_SUNDIAL_LIVE_TMPDIR="$${TMPDIR:?TMPDIR must name a directory for the test homes}" \
		$(XCODEBUILD) -scheme UsageCoreLiveTests test

snapshots: generate
	$(XCODEBUILD) -scheme Snapshots build
	$(PRODUCTS)/Snapshots build/snapshots

# Fails if any dial, in any state, at any menu or widget size, draws its face on its ticks.
check-layout: generate
	$(XCODEBUILD) -scheme Snapshots build
	$(PRODUCTS)/Snapshots --check-layout

lint:
	xcrun swift-format lint -r --strict Sources Tests Tools

# What CI runs: every check that needs neither signing nor a login. Local.xcconfig must exist, but
# nothing is signed, so its values may be placeholders.
UNSIGNED := xcodebuild -project $(PROJECT) -configuration Debug -derivedDataPath $(DERIVED) \
	CODE_SIGNING_ALLOWED=NO

ci: generate lint
	$(UNSIGNED) -scheme Sundial test
	$(UNSIGNED) -scheme Snapshots build
	$(PRODUCTS)/Snapshots --check-layout
	-pluginkit -r "$(APP)/Contents/PlugIns/SundialWidget.appex"

format:
	xcrun swift-format format -i -r Sources Tests Tools

run: build
	-pkill -x "Sundial"
	-pkill -x "SundialWidget"
	open "$(APP)"

ARCHIVE := build/Sundial.xcarchive
ARCHIVED_APP := $(abspath $(DERIVED))/Build/Intermediates.noindex/ArchiveIntermediates/Sundial/InstallationBuildProductsLocation/Applications/Sundial.app
LSREGISTER := /System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister

# Archives Release, which builds the app alone, copies it into /Applications and opens it. The
# Debug copy's widget is unregistered so the widget gallery offers only the installed one. The
# archive's intermediate copy is forgotten too: it shares the installed id, and macOS removes
# the widget from the desktop when it finds a record of that id with no app behind it.
install: generate
	xcodebuild -project $(PROJECT) -scheme Sundial -derivedDataPath $(DERIVED) \
		-allowProvisioningUpdates -archivePath $(ARCHIVE) archive
	-$(LSREGISTER) -u "$(ARCHIVED_APP)/Contents/PlugIns/SundialWidget.appex"
	-$(LSREGISTER) -u "$(ARCHIVED_APP)"
	-pkill -x "Sundial"
	-pkill -x "SundialWidget"
	-pluginkit -r "$(APP)/Contents/PlugIns/SundialWidget.appex"
	rm -rf "/Applications/Sundial.app"
	cp -R "$(ARCHIVE)/Products/Applications/Sundial.app" "/Applications/Sundial.app"
	open "/Applications/Sundial.app"

ICONSET := Sources/Sundial/Assets.xcassets/AppIcon.appiconset

# Draws the icon from Tools/AppIcon.swift at 1024 px and scales it to every size macOS asks for.
icon:
	mkdir -p build
	swiftc -swift-version 5 -O Tools/AppIcon.swift -o build/app-icon
	build/app-icon build/icon-1024.png
	for size in 16 32 128 256 512; do \
		sips -z $$size $$size build/icon-1024.png --out $(ICONSET)/icon_$${size}x$${size}.png >/dev/null; \
		sips -z $$((size * 2)) $$((size * 2)) build/icon-1024.png \
			--out $(ICONSET)/icon_$${size}x$${size}@2x.png >/dev/null; \
	done
