BUILD_DIR := build
XCODEBUILD := xcodebuild -project Pastetron.xcodeproj -scheme Pastetron -derivedDataPath $(BUILD_DIR)
RELEASE := -configuration Release -destination 'generic/platform=macOS'
# macOS refuses to launch a locally signed app that claims iCloud, so these builds go without it.
SIGN_LOCALLY := CODE_SIGN_IDENTITY=- DEVELOPMENT_TEAM= CODE_SIGN_ENTITLEMENTS=

.PHONY: build build-local test clean

build:
	$(XCODEBUILD) $(RELEASE) build

build-local:
	$(XCODEBUILD) $(RELEASE) $(SIGN_LOCALLY) build

test:
	$(XCODEBUILD) -destination 'platform=macOS' $(SIGN_LOCALLY) test

clean:
	rm -rf $(BUILD_DIR)
