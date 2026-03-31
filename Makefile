APP_NAME := SyncthingBar
BUILD_DIR := .build
APP_BUNDLE := $(APP_NAME).app
ARCH := $(shell uname -m)
SOURCES := $(wildcard Sources/*.swift)

.PHONY: build run clean

build: $(APP_BUNDLE)

$(APP_BUNDLE): $(SOURCES) Info.plist
	@mkdir -p $(BUILD_DIR)
	swiftc \
		-parse-as-library \
		-target $(ARCH)-apple-macos13.0 \
		-sdk $(shell xcrun --show-sdk-path) \
		-framework SwiftUI \
		-framework AppKit \
		-framework ServiceManagement \
		-O \
		-o $(BUILD_DIR)/$(APP_NAME) \
		$(SOURCES)
	@mkdir -p $(APP_BUNDLE)/Contents/MacOS
	@cp $(BUILD_DIR)/$(APP_NAME) $(APP_BUNDLE)/Contents/MacOS/
	@cp Info.plist $(APP_BUNDLE)/Contents/
	@echo "Built $(APP_BUNDLE)"

run: build
	@open $(APP_BUNDLE)

clean:
	rm -rf $(BUILD_DIR) $(APP_BUNDLE)
