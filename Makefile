APP        := build/OruKey.app
BIN        := $(APP)/Contents/MacOS/OruKey
SOURCES    := $(wildcard Sources/*.swift)
RESOURCES  := Resources/Info.plist Resources/io.nesin.OruKey.engine.plist
AGENT      := gui/$(shell id -u)/io.nesin.OruKey.engine
OLD_AGENT  := gui/$(shell id -u)/io.nesin.OneKey.engine

# Put `SIGN_ID := <identity or SHA-1>` in local.mk (gitignored) to sign with your own
# certificate; otherwise the app is ad-hoc signed.
-include local.mk
SIGN_ID    ?= -
# `make release`: Developer ID identity and notarytool keychain profile (override in local.mk).
RELEASE_ID     ?= Developer ID Application: Nesin Technologies LLP (G6F5XSRP34)
NOTARY_PROFILE ?= orukey
VERSION    := $(shell /usr/libexec/PlistBuddy -c 'Print CFBundleShortVersionString' Resources/Info.plist)
MIN_MACOS  := 13.0
SWIFTFLAGS := -O -whole-module-optimization -swift-version 5 -module-cache-path build/cache

.PHONY: all clean install run test release

all: $(BIN)

# Unit tests for the pure parts of KeyRemapper (no XCTest; runs with the Command Line Tools).
test:
	@mkdir -p build/obj
	swiftc -swift-version 5 -module-cache-path build/cache Sources/KeyRemapper.swift Tests/main.swift -o build/obj/tests
	./build/obj/tests

$(BIN): $(SOURCES) $(RESOURCES)
	@mkdir -p $(APP)/Contents/MacOS $(APP)/Contents/Library/LaunchAgents build/obj
	swiftc $(SWIFTFLAGS) -target arm64-apple-macos$(MIN_MACOS)  $(SOURCES) -o build/obj/OruKey-arm64
	swiftc $(SWIFTFLAGS) -target x86_64-apple-macos$(MIN_MACOS) $(SOURCES) -o build/obj/OruKey-x86_64
	lipo -create build/obj/OruKey-arm64 build/obj/OruKey-x86_64 -output $(BIN)
	strip -x $(BIN)
	cp Resources/Info.plist $(APP)/Contents/Info.plist
	cp Resources/io.nesin.OruKey.engine.plist $(APP)/Contents/Library/LaunchAgents/
	codesign --force --sign "$(SIGN_ID)" $(APP)

# Stops any running copy, installs, then restarts the background engine on the new build.
# Also removes OneKey, this app's previous name, so two engines never run at once.
install: $(BIN)
	-launchctl bootout $(OLD_AGENT) 2>/dev/null
	-pkill -x OneKey
	rm -rf /Applications/OneKey.app
	-pkill -x OruKey
	rm -rf /Applications/OruKey.app
	cp -R $(APP) /Applications/OruKey.app
	-launchctl kickstart -k $(AGENT) 2>/dev/null
	@echo "Installed to /Applications/OruKey.app"

# Developer ID sign + notarize + staple a copy in build/release, then zip it for download.
release: $(BIN)
	@APP="$(APP)" RELEASE_ID="$(RELEASE_ID)" NOTARY_PROFILE="$(NOTARY_PROFILE)" VERSION="$(VERSION)" scripts/release.sh

run: $(BIN)
	open $(APP)

clean:
	rm -rf build
