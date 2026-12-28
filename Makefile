BUILD_DIR := build
XCODEBUILD := xcodebuild -project Pastetron.xcodeproj -scheme Pastetron -derivedDataPath $(BUILD_DIR)
RELEASE := -configuration Release -destination 'generic/platform=macOS'
SIGN_LOCALLY := CODE_SIGN_IDENTITY=- DEVELOPMENT_TEAM=

.PHONY: build build-local test clean

build:
	$(XCODEBUILD) $(RELEASE) build

build-local:
	$(XCODEBUILD) $(RELEASE) $(SIGN_LOCALLY) build

test:
	$(XCODEBUILD) -destination 'platform=macOS' $(SIGN_LOCALLY) test

clean:
	rm -rf $(BUILD_DIR)
