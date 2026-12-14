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
MIN_MACOS  := 13.0
SWIFTFLAGS := -O -whole-module-optimization -swift-version 5 -module-cache-path build/cache

.PHONY: all clean install run test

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

run: $(BIN)
	open $(APP)

clean:
	rm -rf build
