BUILD_DIR := build
# The date and time in UTC, so that every build gets a higher number. App Store Connect drops zeros at the
# start of the time, so they are left out here too. Otherwise the number would not match the Git tag.
BUILD_NUMBER := $(shell date -u +%Y%m%d.%H%M%S | sed -E 's/\.0+([0-9])/.\1/')
BUILD_OPTIONS = -project Pastetron.xcodeproj -derivedDataPath $(BUILD_DIR) CURRENT_PROJECT_VERSION=$(BUILD_NUMBER)
XCODEBUILD := xcodebuild -scheme Pastetron $(BUILD_OPTIONS)
XCODEBUILD_IOS := xcodebuild -scheme PastetroniOS $(BUILD_OPTIONS)
RELEASE := -configuration Release -destination 'generic/platform=macOS'
NO_ICLOUD := CODE_SIGN_ENTITLEMENTS= ICLOUD_CONTAINER_IDENTIFIER=
# macOS refuses to launch a locally signed app that claims iCloud, so these builds go without it.
SIGN_LOCALLY := CODE_SIGN_IDENTITY=- DEVELOPMENT_TEAM= $(NO_ICLOUD)
# The tests launch the app, which must not open the history and settings of the installed one.
TEST_APP := APP_BUNDLE_IDENTIFIER=cc.matos.PastetronTestHost
# The oldest iOS version that the app supports.
IOS_SIMULATOR := platform=iOS Simulator,name=iPhone 17,OS=27.0

FREE_DIR := $(BUILD_DIR)/free
FREE_ARCHIVE := $(FREE_DIR)/Pastetron.xcarchive
FREE_EXPORT := $(FREE_DIR)/export
FREE_APP := $(FREE_EXPORT)/Pastetron.app
FREE_ZIP := $(FREE_DIR)/Pastetron.zip
# Read from the built app, so that the draft release can't get the version of newer code.
FREE_INFO = $(shell plutil -extract $(1) raw $(FREE_APP)/Contents/Info.plist)
FREE_VERSION = $(call FREE_INFO,CFBundleShortVersionString)
FREE_BUILD = $(call FREE_INFO,CFBundleVersion)
# Set this to -allowProvisioningUpdates if Xcode has to create the Developer ID profile first.
EXPORT_FLAGS :=
# The keychain item that `xcrun notarytool store-credentials` created.
NOTARY_PROFILE := Pastetron

PAID_DIR := $(BUILD_DIR)/paid
PAID_ARCHIVE_MAC := $(PAID_DIR)/Pastetron.xcarchive
PAID_ARCHIVE_IOS := $(PAID_DIR)/PastetroniOS.xcarchive
UPLOAD := xcodebuild -exportArchive -exportOptionsPlist AppStoreExportOptions.plist

.PHONY: build build-local build-ios test test-ios package-free release-free draft-release archive-paid release-paid clean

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

# The free version for GitHub, without iCloud access. Signed with a Developer ID, but not notarized yet.
package-free:
	rm -rf $(FREE_DIR)
	$(XCODEBUILD) $(RELEASE) $(NO_ICLOUD) -archivePath $(FREE_ARCHIVE) archive
	xcodebuild -exportArchive -archivePath $(FREE_ARCHIVE) -exportPath $(FREE_EXPORT) -exportOptionsPlist ExportOptions.plist $(EXPORT_FLAGS)
	ditto -c -k --keepParent $(FREE_APP) $(FREE_ZIP)

release-free: package-free
	xcrun notarytool submit $(FREE_ZIP) --keychain-profile $(NOTARY_PROFILE) --wait
	xcrun stapler staple $(FREE_APP)
	spctl --assess --type execute --verbose $(FREE_APP)
	ditto -c -k --keepParent $(FREE_APP) $(FREE_ZIP)

# Uploads what `make release-free` built to a draft release, which only people with write access can see.
# The version tag must be on GitHub, and on the commit that the app was built from.
draft-release:
	xcrun stapler validate $(FREE_APP)
	test "$$(git rev-parse 'v$(FREE_VERSION)^{commit}')" = "$$(git rev-parse 'build-$(FREE_BUILD)^{commit}')"
	grep -qxF '## PasteTron $(FREE_VERSION)' RELEASE_NOTES.md
	# GitHub would accept a second draft for the same tag.
	! gh release view v$(FREE_VERSION) >/dev/null 2>&1
	awk '/^## /{on = ($$0 == "## PasteTron $(FREE_VERSION)"); next} on' RELEASE_NOTES.md | \
		gh release create v$(FREE_VERSION) $(FREE_ZIP) --draft --verify-tag --title 'PasteTron $(FREE_VERSION)' --notes-file -

# The Mac and iOS apps for the App Store, with iCloud access.
archive-paid:
	rm -rf $(PAID_DIR)
	$(XCODEBUILD) $(RELEASE) -archivePath $(PAID_ARCHIVE_MAC) archive
	$(XCODEBUILD_IOS) -configuration Release -destination 'generic/platform=iOS' -archivePath $(PAID_ARCHIVE_IOS) archive

# Uploads to App Store Connect, but doesn't submit for review.
release-paid: archive-paid
	$(UPLOAD) -archivePath $(PAID_ARCHIVE_MAC) $(EXPORT_FLAGS)
	$(UPLOAD) -archivePath $(PAID_ARCHIVE_IOS) $(EXPORT_FLAGS)

clean:
	rm -rf $(BUILD_DIR)
