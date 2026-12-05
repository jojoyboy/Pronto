APP_NAME = Pronto
VERSION := $(shell /usr/libexec/PlistBuddy -c 'Print CFBundleShortVersionString' Resources/Info.plist)
BUILD_DIR = build.noindex
APP_BUNDLE = $(BUILD_DIR)/$(APP_NAME).app
CONTENTS_DIR = $(APP_BUNDLE)/Contents
MACOS_DIR = $(CONTENTS_DIR)/MacOS
RESOURCES_DIR = $(CONTENTS_DIR)/Resources
ZIP_NAME = Pronto-macOS.zip
ZIP_PATH = $(BUILD_DIR)/$(ZIP_NAME)
PKG_NAME = Pronto-Installer.pkg
PKG_PATH = $(BUILD_DIR)/$(PKG_NAME)
PKG_ROOT = $(BUILD_DIR)/pkg_root

SWIFT_ENV = TMPDIR=/tmp CLANG_MODULE_CACHE_PATH=/tmp/clang-cache SWIFTPM_MODULECACHE_OVERRIDE=/tmp/swiftpm-cache
SWIFT_FLAGS = --disable-sandbox -Xswiftc -module-cache-path -Xswiftc /tmp/clang-cache -Xcc -fmodules-cache-path=/tmp/clang-cache
RELEASE_FLAGS = $(SWIFT_FLAGS) -Xswiftc -Osize -Xlinker -dead_strip

.PHONY: all build test app icon zip pkg dist run install clean

all: app

build:
	$(SWIFT_ENV) swift build -c release $(RELEASE_FLAGS)

test:
	$(SWIFT_ENV) swift run $(SWIFT_FLAGS) ProntoTests

icon:
	@mkdir -p Resources
	@swift -module-cache-path /tmp/clang-cache Tools/GenerateIcon.swift Resources/AppIcon.icns

app: build
	@if [ ! -f Resources/AppIcon.icns ]; then swift -module-cache-path /tmp/clang-cache Tools/GenerateIcon.swift Resources/AppIcon.icns; fi
	@mkdir -p $(MACOS_DIR) $(RESOURCES_DIR)
	@cp .build/release/$(APP_NAME) $(MACOS_DIR)/$(APP_NAME)
	@strip -x $(MACOS_DIR)/$(APP_NAME)
	@cp Resources/Info.plist $(CONTENTS_DIR)/Info.plist
	@cp Resources/AppIcon.icns $(RESOURCES_DIR)/AppIcon.icns
	@codesign --force --deep --sign - --identifier "com.jojoyboy.Pronto" -r='designated => identifier "com.jojoyboy.Pronto"' $(APP_BUNDLE)
	@touch $(APP_BUNDLE)
	@echo "Built $(APP_BUNDLE) (v$(VERSION))"

zip: app
	@ditto -c -k --keepParent $(APP_BUNDLE) $(ZIP_PATH)
	@echo "Created $(ZIP_PATH)"

pkg: app zip
	@rm -rf $(PKG_ROOT)
	@mkdir -p $(PKG_ROOT)/Applications
	@cp -R $(APP_BUNDLE) $(PKG_ROOT)/Applications/
	@pkgbuild --root $(PKG_ROOT) --identifier com.jojoyboy.Pronto --version $(VERSION) $(PKG_PATH)
	@rm -rf $(PKG_ROOT)
	@echo "Created $(PKG_PATH)"

dist: pkg zip
	@shasum -a 256 $(ZIP_PATH) $(PKG_PATH)

run: app
	@open $(APP_BUNDLE)

install: app
	@pkill -x $(APP_NAME) 2>/dev/null || true
	@rm -rf /Applications/$(APP_NAME).app
	@cp -R $(APP_BUNDLE) /Applications/$(APP_NAME).app
	@codesign --force --deep --sign - --identifier "com.jojoyboy.Pronto" -r='designated => identifier "com.jojoyboy.Pronto"' /Applications/$(APP_NAME).app
	@touch /Applications/$(APP_NAME).app
	@echo "Installed /Applications/$(APP_NAME).app"

clean:
	@rm -rf $(BUILD_DIR) .build
