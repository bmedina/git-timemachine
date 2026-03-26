APP_NAME     := GitTimeMachine
APP_BUNDLE   := build/$(APP_NAME).app
BUNDLE_ZIP   := build/$(APP_NAME).zip
CONTENTS     := $(APP_BUNDLE)/Contents
MACOS_DIR    := $(CONTENTS)/MacOS
RESOURCES_DIR := $(CONTENTS)/Resources

IDENTITY     := Developer ID Application: YOUR NAME (TEAMID)
PROFILE      := notarytool-profile
BUNDLE_ID    := io.github.bmedina.git-timemachine
ENTITLEMENTS := Resources/Entitlements.plist

.PHONY: build bundle install icns sign notarize release

icns:
	scripts/make_icns.sh Resources/TimeLapse-macOS-Default-1024x1024@1x.png

build:
	swift build -c release

bundle: build
	mkdir -p $(MACOS_DIR) $(RESOURCES_DIR)
	cp .build/release/GitTimeMachineApp $(MACOS_DIR)/GitTimeMachine
	cp Resources/AppIcon.icns $(RESOURCES_DIR)/AppIcon.icns
	cp Resources/Info.plist $(CONTENTS)/Info.plist

install: notarize
	ditto -c -k --sequesterRsrc --keepParent $(APP_BUNDLE) $(BUNDLE_ZIP)

sign: bundle
	codesign --force --deep --options runtime \
	  --entitlements $(ENTITLEMENTS) \
	  --sign "$(IDENTITY)" \
	  --timestamp \
	  $(APP_BUNDLE)
	codesign --verify --deep --strict $(APP_BUNDLE)
	spctl --assess --type execute $(APP_BUNDLE)

notarize: sign
	ditto -c -k --sequesterRsrc --keepParent $(APP_BUNDLE) $(BUNDLE_ZIP)
	xcrun notarytool submit $(BUNDLE_ZIP) \
	  --keychain-profile $(PROFILE) \
	  --wait
	xcrun stapler staple $(APP_BUNDLE)
	rm $(BUNDLE_ZIP)

release: install
