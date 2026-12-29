# Cassini — build, bundle and run.
#
#   make app      build/Cassini.app (release, icon, Info.plist, signed)
#   make open     build the app and launch it
#   make run      debug build, run from the terminal
#   make selftest demo photos + simulator + scripted key presses; window snapshots in ./selftest-out
#   make icon     redraw Resources/AppIcon-1024.png and Resources/AppIcon.icns
#
# Releasing (see RELEASING.md):
#   make bump V=0.2.0   set the version in Info.plist (and bump the build number)
#   make dist           build/Cassini-<version>.zip + .sha256, signed and checked by Apple
#   make notes          print this version's CHANGELOG section (the release notes)
#   make publish        put the files from `make dist` on GitHub as a release
#   make install        copy build/Cassini.app to /Applications
#
# Info.plist is also embedded into the bare binary (linker section), the same way FujiKit's `fuji` CLI does it, so
# `make run` can ask for USB camera access too.

VERSION     := $(shell /usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' Sources/Cassini/Info.plist)
PLIST       := $(CURDIR)/Sources/Cassini/Info.plist
PLIST_FLAGS := -Xlinker -sectcreate -Xlinker __TEXT -Xlinker __info_plist -Xlinker "$(PLIST)"

BUILD       := $(shell /usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' Sources/Cassini/Info.plist)
NEXT_BUILD  := $(shell echo $$(( $(BUILD) + 1 )))

# Signed with this Mac's Developer ID certificate if it has one, otherwise ad hoc, which is enough to run it on this Mac.
DEVELOPER_ID := $(shell security find-identity -v -p codesigning 2>/dev/null | awk '/Developer ID Application/ {print $$2; exit}')
CODESIGN     := codesign --force --options runtime --entitlements Resources/Cassini.entitlements --sign $(or $(DEVELOPER_ID),-)
# The login for Apple's check, saved with `xcrun notarytool store-credentials notary`.
NOTARY       ?= notary
ZIP          := build/Cassini-$(VERSION).zip

.PHONY: build test release app open dist notes publish bump install run selftest icon clean
build:
	swift build $(PLIST_FLAGS)

# No camera needed: scratch folders, a stand-in camera and a stand-in card.
test:
	swift test

release:
	swift build -c release $(PLIST_FLAGS)

# Without debug information (strip), which would hold the paths of the source files on this Mac.
app: release
	rm -rf build/Cassini.app
	mkdir -p build/Cassini.app/Contents/MacOS build/Cassini.app/Contents/Resources
	cp .build/release/Cassini build/Cassini.app/Contents/MacOS/Cassini
	strip -S build/Cassini.app/Contents/MacOS/Cassini
	cp "$(PLIST)" build/Cassini.app/Contents/Info.plist
	cp Resources/AppIcon.icns build/Cassini.app/Contents/Resources/AppIcon.icns
	printf 'APPL????' > build/Cassini.app/Contents/PkgInfo
	$(CODESIGN) --timestamp=none build/Cassini.app
	@echo "built build/Cassini.app $(VERSION)"

open: app
	open build/Cassini.app

# What people download. Apple checks it (notarisation), and its approval is attached to the app, so it opens without a warning.
# The .source file remembers which commit it was built from, for `make publish`.
dist: app
	@test -n "$(DEVELOPER_ID)" || (echo "No Developer ID Application certificate on this Mac, see RELEASING.md" && exit 1)
	@! grep -rqF "$(HOME)" build/Cassini.app || (echo "The app contains paths from your home folder." && exit 1)
	$(CODESIGN) --timestamp build/Cassini.app
	codesign --verify --strict build/Cassini.app
	ditto -c -k --keepParent build/Cassini.app build/for-apple.zip
	xcrun notarytool submit build/for-apple.zip --keychain-profile "$(NOTARY)" --wait
	xcrun stapler staple build/Cassini.app
	spctl --assess --type execute build/Cassini.app
	ditto -c -k --keepParent build/Cassini.app $(ZIP)
	cd build && shasum -a 256 Cassini-$(VERSION).zip > Cassini-$(VERSION).zip.sha256
	git describe --tags --always --dirty > $(ZIP).source
	@cat $(ZIP).sha256

notes:
	@Scripts/release-notes.sh $(VERSION)

# Only a zip built from the tag itself, without other changes. The tag has to be on GitHub already.
publish:
	@test "$$(cat $(ZIP).source)" = "v$(VERSION)" || (echo "Tag v$(VERSION) first, then run make dist again." && exit 1)
	cd build && shasum -a 256 -c Cassini-$(VERSION).zip.sha256
	Scripts/release-notes.sh $(VERSION) > build/notes.md
	test -s build/notes.md
	gh release create v$(VERSION) $(ZIP) $(ZIP).sha256 --title "Cassini $(VERSION)" --notes-file build/notes.md --verify-tag

# make bump V=0.2.0 — the version a release will carry; the build number goes up by one.
bump:
	@test -n "$(V)" || (echo "usage: make bump V=x.y.z" && exit 1)
	/usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $(V)" Sources/Cassini/Info.plist
	/usr/libexec/PlistBuddy -c "Set :CFBundleVersion $(NEXT_BUILD)" Sources/Cassini/Info.plist
	@echo "version $(V) (build $(NEXT_BUILD)); now add a ## [$(V)] section to CHANGELOG.md"

# Replaces /Applications/Cassini.app with this build (quit Cassini first).
install: app
	@if pgrep -x Cassini >/dev/null; then echo "Quit Cassini first." && exit 1; fi
	ditto build/Cassini.app /Applications/Cassini.app
	@echo "installed /Applications/Cassini.app $(VERSION)"

run: build
	.build/debug/Cassini

selftest: build
	rm -rf selftest-out
	CASSINI_SELFTEST="$(CURDIR)/selftest-out" .build/debug/Cassini   # demo photos + simulator

# The icon: an Ai (indigo) star printed on Shironeri washi (Scripts/icon-star.swift, variant 3).
icon:
	swift Scripts/icon-star.swift Resources 3-ai-shironeri
	mv Resources/3-ai-shironeri.png Resources/AppIcon-1024.png
	rm -rf Resources/AppIcon.iconset
	mkdir -p Resources/AppIcon.iconset
	for s in 16 32 128 256 512; do \
		sips -z $$s $$s Resources/AppIcon-1024.png --out Resources/AppIcon.iconset/icon_$${s}x$${s}.png >/dev/null; \
		sips -z $$((s*2)) $$((s*2)) Resources/AppIcon-1024.png --out Resources/AppIcon.iconset/icon_$${s}x$${s}@2x.png >/dev/null; \
	done
	iconutil -c icns Resources/AppIcon.iconset -o Resources/AppIcon.icns
	rm -rf Resources/AppIcon.iconset

clean:
	swift package clean
	rm -rf build selftest-out
