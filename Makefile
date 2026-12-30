BUILD_DIR := build
# The date and time in UTC, so that every build gets a higher number.
BUILD_NUMBER := $(shell date -u +%Y%m%d.%H%M%S)
BUILD_OPTIONS = -project Pastetron.xcodeproj -derivedDataPath $(BUILD_DIR) CURRENT_PROJECT_VERSION=$(BUILD_NUMBER)
XCODEBUILD := xcodebuild -scheme Pastetron $(BUILD_OPTIONS)
XCODEBUILD_IOS := xcodebuild -scheme PastetroniOS $(BUILD_OPTIONS)
RELEASE := -configuration Release -destination 'generic/platform=macOS'
# macOS refuses to launch a locally signed app that claims iCloud, so these builds go without it.
SIGN_LOCALLY := CODE_SIGN_IDENTITY=- DEVELOPMENT_TEAM= CODE_SIGN_ENTITLEMENTS= ICLOUD_CONTAINER_IDENTIFIER=
# The tests launch the app, which must not open the history and settings of the installed one.
TEST_APP := APP_BUNDLE_IDENTIFIER=cc.matos.PastetronTestHost
# The oldest iOS version that the app supports.
IOS_SIMULATOR := platform=iOS Simulator,name=iPhone 17,OS=27.0

ARCHIVE := $(BUILD_DIR)/Pastetron.xcarchive
EXPORT_DIR := $(BUILD_DIR)/export
EXPORT_OPTIONS := ExportOptions.plist
# Set this to -allowProvisioningUpdates if Xcode has to create the Developer ID profile first.
EXPORT_FLAGS :=
RELEASE_APP := $(EXPORT_DIR)/Pastetron.app
RELEASE_ZIP := $(BUILD_DIR)/Pastetron.zip
# The keychain item that `xcrun notarytool store-credentials` created.
NOTARY_PROFILE := Pastetron

.PHONY: build build-local build-ios test test-ios package release clean

build:
	$(XCODEBUILD) $(RELEASE) build

build-local:
	$(XCODEBUILD) $(RELEASE) $(SIGN_LOCALLY) build

# For the simulator, which needs no signing.
build-ios:
	$(XCODEBUILD_IOS) -configuration Release -destination 'generic/platform=iOS Simulator' $(SIGN_LOCALLY) build

test:
	$(XCODEBUILD) -destination 'platform=macOS' $(SIGN_LOCALLY) $(TEST_APP) test

test-ios:
	$(XCODEBUILD_IOS) -destination '$(IOS_SIMULATOR)' $(SIGN_LOCALLY) $(TEST_APP) test

# Signed with a Developer ID and uses the production iCloud environment, but not notarized yet.
package:
	rm -rf $(ARCHIVE) $(EXPORT_DIR) $(RELEASE_ZIP)
	$(XCODEBUILD) $(RELEASE) -archivePath $(ARCHIVE) archive
	xcodebuild -exportArchive -archivePath $(ARCHIVE) -exportPath $(EXPORT_DIR) -exportOptionsPlist $(EXPORT_OPTIONS) $(EXPORT_FLAGS)
	ditto -c -k --keepParent $(RELEASE_APP) $(RELEASE_ZIP)

release: package
	xcrun notarytool submit $(RELEASE_ZIP) --keychain-profile $(NOTARY_PROFILE) --wait
	xcrun stapler staple $(RELEASE_APP)
	spctl --assess --type execute --verbose $(RELEASE_APP)
	ditto -c -k --keepParent $(RELEASE_APP) $(RELEASE_ZIP)

clean:
	rm -rf $(BUILD_DIR)
