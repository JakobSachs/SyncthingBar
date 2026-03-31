APP_NAME := SyncthingBar
BUILD_DIR := .build
APP_BUNDLE := $(APP_NAME).app
ARCH := $(shell uname -m)
SOURCES := $(wildcard Sources/*.swift)
ICON := $(BUILD_DIR)/AppIcon.icns

.PHONY: build run clean install dmg icon

build: $(APP_BUNDLE)

$(APP_BUNDLE): $(SOURCES) Info.plist $(ICON)
	@mkdir -p $(APP_BUNDLE)/Contents/MacOS $(APP_BUNDLE)/Contents/Resources
	swiftc \
		-parse-as-library \
		-target $(ARCH)-apple-macos13.0 \
		-sdk $(shell xcrun --show-sdk-path) \
		-framework SwiftUI \
		-framework AppKit \
		-framework ServiceManagement \
		-O \
		-o $(APP_BUNDLE)/Contents/MacOS/$(APP_NAME) \
		$(SOURCES)
	@cp Info.plist $(APP_BUNDLE)/Contents/
	@cp $(ICON) $(APP_BUNDLE)/Contents/Resources/
	@echo "Built $(APP_BUNDLE)"

$(ICON):
	@mkdir -p $(BUILD_DIR)
	@swift scripts/gen-icon.swift $(BUILD_DIR)

icon: $(ICON)

run: build
	@open $(APP_BUNDLE)

install: build
	@cp -r $(APP_BUNDLE) /Applications/
	@echo "Installed to /Applications/$(APP_BUNDLE)"

dmg: build
	@rm -rf $(BUILD_DIR)/dmg $(APP_NAME).dmg
	@mkdir -p $(BUILD_DIR)/dmg
	@cp -r $(APP_BUNDLE) $(BUILD_DIR)/dmg/
	@ln -s /Applications $(BUILD_DIR)/dmg/Applications
	@hdiutil create -volname $(APP_NAME) -srcfolder $(BUILD_DIR)/dmg \
		-ov -format UDZO $(APP_NAME).dmg -quiet
	@rm -rf $(BUILD_DIR)/dmg
	@echo "Created $(APP_NAME).dmg"

clean:
	rm -rf $(BUILD_DIR) $(APP_BUNDLE) $(APP_NAME).dmg
