# Cassini — build, bundle and run.
#
#   make app      build/Cassini.app (release, icon, Info.plist, ad-hoc signed)
#   make open     build the app and launch it
#   make zip      build/Cassini-<version>.zip to share
#   make run      debug build, run from the terminal
#   make selftest demo photos + simulator + scripted key presses; window snapshots in ./selftest-out
#   make icon     redraw Resources/AppIcon-1024.png and Resources/AppIcon.icns
#
# Releasing (see RELEASING.md):
#   make bump V=0.2.0   set the version in Info.plist (and bump the build number)
#   make dist           build/Cassini-<version>.zip + .sha256, what a GitHub release ships
#   make notes          print this version's CHANGELOG section (the release notes)
#   make install        copy build/Cassini.app to /Applications
#
# Info.plist is also embedded into the bare binary (linker section), the same way FujiKit's `fuji` CLI does it, so
# `make run` can ask for USB camera access too.

VERSION     := $(shell /usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' Sources/Cassini/Info.plist)
PLIST       := $(CURDIR)/Sources/Cassini/Info.plist
PLIST_FLAGS := -Xlinker -sectcreate -Xlinker __TEXT -Xlinker __info_plist -Xlinker "$(PLIST)"

BUILD       := $(shell /usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' Sources/Cassini/Info.plist)
NEXT_BUILD  := $(shell echo $$(( $(BUILD) + 1 )))

.PHONY: build test release app open zip dist notes bump install run selftest icon clean
build:
	swift build $(PLIST_FLAGS)

# No camera needed: scratch folders, a stand-in camera and a stand-in card.
test:
	swift test

release:
	swift build -c release $(PLIST_FLAGS)

app: release
	rm -rf build/Cassini.app
	mkdir -p build/Cassini.app/Contents/MacOS build/Cassini.app/Contents/Resources
	cp .build/release/Cassini build/Cassini.app/Contents/MacOS/Cassini
	cp "$(PLIST)" build/Cassini.app/Contents/Info.plist
	cp Resources/AppIcon.icns build/Cassini.app/Contents/Resources/AppIcon.icns
	printf 'APPL????' > build/Cassini.app/Contents/PkgInfo
	codesign --force --sign - --timestamp=none build/Cassini.app
	@echo "built build/Cassini.app $(VERSION)"

open: app
	open build/Cassini.app

zip: app
	cd build && ditto -c -k --keepParent Cassini.app Cassini-$(VERSION).zip
	@echo "built build/Cassini-$(VERSION).zip"

dist: zip
	cd build && shasum -a 256 Cassini-$(VERSION).zip > Cassini-$(VERSION).zip.sha256
	@cat build/Cassini-$(VERSION).zip.sha256

notes:
	@Scripts/release-notes.sh $(VERSION)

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
