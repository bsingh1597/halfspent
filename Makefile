PROJECT := Sundial.xcodeproj
DERIVED := build/DerivedData
PRODUCTS := $(DERIVED)/Build/Products/Debug
APP := $(PRODUCTS)/Sundial.app
XCODEBUILD := xcodebuild -project $(PROJECT) -configuration Debug \
	-derivedDataPath $(DERIVED) -allowProvisioningUpdates

.PHONY: generate build test test-live snapshots check-layout lint format run install icon

# xcodegen lists source files at generation time, so new files need a fresh project.
generate:
	xcodegen generate --quiet

build: generate
	$(XCODEBUILD) -scheme Sundial build

# Hermetic: never starts claude or codex.
test: generate
	$(XCODEBUILD) -scheme Sundial test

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
	xcrun swift-format lint -r --strict Sources Tests

format:
	xcrun swift-format format -i -r Sources Tests

run: build
	-pkill -x "Sundial"
	-pkill -x "SundialWidget"
	open "$(APP)"

ARCHIVE := build/Sundial.xcarchive

# Archives Release, which builds the app alone, copies it into /Applications and opens it. The
# Debug copy's widget is unregistered so the widget gallery offers only the installed one.
install: generate
	xcodebuild -project $(PROJECT) -scheme Sundial -derivedDataPath $(DERIVED) \
		-allowProvisioningUpdates -archivePath $(ARCHIVE) archive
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
