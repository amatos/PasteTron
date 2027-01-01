BUILD_DIR := build
# The date and time in UTC, so that every build gets a higher number. App Store Connect drops zeros at the
# start of the time, so they are left out here too. Otherwise the number would not match the Git tag.
BUILD_NUMBER := $(shell date -u +%Y%m%d.%H%M%S | sed -E 's/\.0+([0-9])/.\1/')
BUILD_OPTIONS = -project Pastetron.xcodeproj -derivedDataPath $(BUILD_DIR) CURRENT_PROJECT_VERSION=$(BUILD_NUMBER)
XCODEBUILD := xcodebuild -scheme Pastetron $(BUILD_OPTIONS)
XCODEBUILD_FREE := xcodebuild -scheme PastetronFree $(BUILD_OPTIONS)
XCODEBUILD_IOS := xcodebuild -scheme PastetroniOS $(BUILD_OPTIONS)
RELEASE := -configuration Release -destination 'generic/platform=macOS'
SIGN_ADHOC := CODE_SIGN_IDENTITY=- DEVELOPMENT_TEAM=
# macOS refuses to launch a locally signed app that claims iCloud, so these builds go without it.
SIGN_LOCALLY := $(SIGN_ADHOC) CODE_SIGN_ENTITLEMENTS= ICLOUD_CONTAINER_IDENTIFIER=
# The tests launch the app, which must not open the history and settings of the installed one.
TEST_APP := APP_BUNDLE_IDENTIFIER=cc.matos.PastetronTestHost
# The oldest iOS version that the app supports.
IOS_SIMULATOR := platform=iOS Simulator,name=iPhone 17,OS=27.0

FREE_DIR := $(BUILD_DIR)/free
FREE_ARCHIVE := $(FREE_DIR)/Pastetron.xcarchive
FREE_EXPORT := $(FREE_DIR)/export
FREE_APP := $(FREE_EXPORT)/Pastetron.app
FREE_ZIP := $(FREE_DIR)/Pastetron.zip
FREE_UPDATES := $(FREE_DIR)/updates
# Read from the built app, so that the draft release can't get the version of newer code.
FREE_INFO = $(shell plutil -extract $(1) raw $(FREE_APP)/Contents/Info.plist)
FREE_VERSION = $(call FREE_INFO,CFBundleShortVersionString)
FREE_BUILD = $(call FREE_INFO,CFBundleVersion)
# Prints the section for the version from the release notes. Make needs \ before each #.
FREE_NOTES = awk '/^\#\# /{on = ($$0 == "\#\# PasteTron $(FREE_VERSION)"); next} on' RELEASE_NOTES.md
# Where the app downloads the zip of a release. Another address is only useful to test updates.
DOWNLOAD_URL = https://github.com/amatos/PasteTron/releases/download/v$(FREE_VERSION)/
GENERATE_APPCAST := $(BUILD_DIR)/SourcePackages/artifacts/sparkle/Sparkle/bin/generate_appcast
# Set this to -allowProvisioningUpdates if Xcode has to create the Developer ID profile first.
EXPORT_FLAGS :=
# The keychain item that `xcrun notarytool store-credentials` created.
NOTARY_PROFILE := Pastetron

PAID_DIR := $(BUILD_DIR)/paid
PAID_ARCHIVE_MAC := $(PAID_DIR)/Pastetron.xcarchive
PAID_APP := $(PAID_ARCHIVE_MAC)/Products/Applications/Pastetron.app
PAID_ARCHIVE_IOS := $(PAID_DIR)/PastetroniOS.xcarchive
UPLOAD := xcodebuild -exportArchive -exportOptionsPlist AppStoreExportOptions.plist

.PHONY: build build-local build-free-local build-ios test test-ios package-free release-free appcast draft-release archive-paid check-paid release-paid clean

build:
	$(XCODEBUILD) $(RELEASE) build

build-local:
	$(XCODEBUILD) $(RELEASE) $(SIGN_LOCALLY) build

# The free version with Sparkle. macOS doesn't load frameworks without a team in the hardened runtime. This is an
# archive, so that Sparkle can't end up in the app that `make build` leaves in the build folder.
build-free-local:
	$(XCODEBUILD_FREE) $(RELEASE) $(SIGN_ADHOC) ENABLE_HARDENED_RUNTIME=NO -archivePath $(BUILD_DIR)/free-local/Pastetron.xcarchive archive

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
	$(XCODEBUILD_FREE) $(RELEASE) -archivePath $(FREE_ARCHIVE) archive
	xcodebuild -exportArchive -archivePath $(FREE_ARCHIVE) -exportPath $(FREE_EXPORT) -exportOptionsPlist ExportOptions.plist $(EXPORT_FLAGS)
	ditto -c -k --keepParent $(FREE_APP) $(FREE_ZIP)

release-free: package-free
	xcrun notarytool submit $(FREE_ZIP) --keychain-profile $(NOTARY_PROFILE) --wait
	xcrun stapler staple $(FREE_APP)
	spctl --assess --type execute --verbose $(FREE_APP)
	ditto -c -k --keepParent $(FREE_APP) $(FREE_ZIP)

# The update feed for what `make release-free` built, signed with the key that Sparkle keeps in the keychain.
appcast:
	xcrun stapler validate $(FREE_APP)
	grep -qxF '## PasteTron $(FREE_VERSION)' RELEASE_NOTES.md
	rm -rf $(FREE_UPDATES)
	mkdir $(FREE_UPDATES)
	cp $(FREE_ZIP) $(FREE_UPDATES)/Pastetron.zip
	$(FREE_NOTES) > $(FREE_UPDATES)/Pastetron.md
	$(GENERATE_APPCAST) --download-url-prefix '$(DOWNLOAD_URL)' --embed-release-notes -o $(FREE_UPDATES)/appcast.xml $(FREE_UPDATES)
	grep -q edSignature $(FREE_UPDATES)/appcast.xml

# Uploads what `make release-free` built to a draft release, which only people with write access can see.
# The version tag must be on GitHub, and on the commit that the app was built from.
draft-release:
	xcrun stapler validate $(FREE_APP)
	test "$$(git rev-parse 'v$(FREE_VERSION)^{commit}')" = "$$(git rev-parse 'build-$(FREE_BUILD)^{commit}')"
	grep -qxF '## PasteTron $(FREE_VERSION)' RELEASE_NOTES.md
	# GitHub would accept a second draft for the same tag.
	! gh release view v$(FREE_VERSION) >/dev/null 2>&1
	$(FREE_NOTES) | \
		gh release create v$(FREE_VERSION) $(FREE_ZIP) --draft --verify-tag --title 'PasteTron $(FREE_VERSION)' --notes-file -

# The Mac and iOS apps for the App Store, with iCloud access.
archive-paid:
	rm -rf $(PAID_DIR)
	$(XCODEBUILD) $(RELEASE) -archivePath $(PAID_ARCHIVE_MAC) archive
	$(XCODEBUILD_IOS) -configuration Release -destination 'generic/platform=iOS' -archivePath $(PAID_ARCHIVE_IOS) archive
	$(MAKE) check-paid

# The App Store doesn't allow apps that update themselves.
check-paid:
	test -x $(PAID_APP)/Contents/MacOS/Pastetron
	! find $(PAID_APP) -iname '*sparkle*' | grep .
	! plutil -p $(PAID_APP)/Contents/Info.plist | grep '"SU[A-Z]'
	! codesign -d --entitlements - $(PAID_APP) 2>&1 | grep -e '-spk[si]'
	! otool -L $(PAID_APP)/Contents/MacOS/Pastetron | grep -i sparkle

# Uploads to App Store Connect, but doesn't submit for review.
release-paid: archive-paid
	$(UPLOAD) -archivePath $(PAID_ARCHIVE_MAC) $(EXPORT_FLAGS)
	$(UPLOAD) -archivePath $(PAID_ARCHIVE_IOS) $(EXPORT_FLAGS)

clean:
	rm -rf $(BUILD_DIR)
