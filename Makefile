APP        := build/OneKey.app
BIN        := $(APP)/Contents/MacOS/OneKey
SOURCES    := $(wildcard Sources/*.swift)
RESOURCES  := Resources/Info.plist Resources/io.nesin.OneKey.engine.plist
AGENT      := gui/$(shell id -u)/io.nesin.OneKey.engine

# Put `SIGN_ID := <identity or SHA-1>` in local.mk (gitignored) to sign with your own
# certificate; otherwise the app is ad-hoc signed.
-include local.mk
SIGN_ID    ?= -
MIN_MACOS  := 13.0
SWIFTFLAGS := -O -whole-module-optimization -swift-version 5 -module-cache-path build/cache

.PHONY: all clean install run

all: $(BIN)

$(BIN): $(SOURCES) $(RESOURCES)
	@mkdir -p $(APP)/Contents/MacOS $(APP)/Contents/Library/LaunchAgents build/obj
	swiftc $(SWIFTFLAGS) -target arm64-apple-macos$(MIN_MACOS)  $(SOURCES) -o build/obj/OneKey-arm64
	swiftc $(SWIFTFLAGS) -target x86_64-apple-macos$(MIN_MACOS) $(SOURCES) -o build/obj/OneKey-x86_64
	lipo -create build/obj/OneKey-arm64 build/obj/OneKey-x86_64 -output $(BIN)
	strip -x $(BIN)
	cp Resources/Info.plist $(APP)/Contents/Info.plist
	cp Resources/io.nesin.OneKey.engine.plist $(APP)/Contents/Library/LaunchAgents/
	codesign --force --sign "$(SIGN_ID)" $(APP)

# Stops any running copy, installs, then restarts the background engine on the new build.
install: $(BIN)
	-pkill -x OneKey
	rm -rf /Applications/OneKey.app
	cp -R $(APP) /Applications/OneKey.app
	-launchctl kickstart -k $(AGENT) 2>/dev/null
	@echo "Installed to /Applications/OneKey.app"

run: $(BIN)
	open $(APP)

clean:
	rm -rf build
