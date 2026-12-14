APP        := build/OneKey.app
BIN        := $(APP)/Contents/MacOS/OneKey
SOURCES    := $(wildcard Sources/*.swift)
SIGN_ID    ?= -
MIN_MACOS  := 13.0
SWIFTFLAGS := -O -whole-module-optimization -swift-version 5 -module-cache-path build/cache

.PHONY: all clean install run

all: $(BIN)

$(BIN): $(SOURCES) Resources/Info.plist
	@mkdir -p $(APP)/Contents/MacOS build/obj
	swiftc $(SWIFTFLAGS) -target arm64-apple-macos$(MIN_MACOS)  $(SOURCES) -o build/obj/OneKey-arm64
	swiftc $(SWIFTFLAGS) -target x86_64-apple-macos$(MIN_MACOS) $(SOURCES) -o build/obj/OneKey-x86_64
	lipo -create build/obj/OneKey-arm64 build/obj/OneKey-x86_64 -output $(APP)/Contents/MacOS/OneKey
	strip -x $(APP)/Contents/MacOS/OneKey
	cp Resources/Info.plist $(APP)/Contents/Info.plist
	codesign --force --sign "$(SIGN_ID)" $(APP)

install: $(BIN)
	rm -rf /Applications/OneKey.app
	cp -R $(APP) /Applications/OneKey.app
	@echo "Installed to /Applications/OneKey.app"

run: $(BIN)
	open $(APP)

clean:
	rm -rf build
