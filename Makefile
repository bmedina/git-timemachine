APP_NAME     := GitTimeMachine
APP_BUNDLE   := build/$(APP_NAME).app
CONTENTS     := $(APP_BUNDLE)/Contents
MACOS_DIR    := $(CONTENTS)/MacOS
RESOURCES_DIR := $(CONTENTS)/Resources

.PHONY: build bundle install icns

icns:
	scripts/make_icns.sh

build:
	swift build -c release

bundle: build
	mkdir -p $(MACOS_DIR) $(RESOURCES_DIR)
	cp .build/release/GitTimeMachineApp $(MACOS_DIR)/GitTimeMachine
	cp Resources/AppIcon.icns $(RESOURCES_DIR)/AppIcon.icns
	cp Resources/Info.plist $(CONTENTS)/Info.plist

install: bundle
	cp -R $(APP_BUNDLE) /Applications/$(APP_NAME).app
