# Cassini — build, bundle and run.
#
#   make app      build/Cassini.app (release, icon, Info.plist, ad-hoc signed)
#   make open     build the app and launch it
#   make zip      build/Cassini-<version>.zip to share
#   make run      debug build, run from the terminal
#   make selftest demo photos + simulator + scripted key presses; window snapshots in ./selftest-out
#   make icon     redraw Resources/AppIcon-1024.png and Resources/AppIcon.icns
#
# Info.plist is also embedded into the bare binary (linker section), the same way FujiKit's `fuji` CLI does it, so
# `make run` can ask for USB camera access too.

VERSION     := $(shell /usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' Sources/Cassini/Info.plist)
PLIST       := $(CURDIR)/Sources/Cassini/Info.plist
PLIST_FLAGS := -Xlinker -sectcreate -Xlinker __TEXT -Xlinker __info_plist -Xlinker "$(PLIST)"

.PHONY: build release app open zip run selftest icon clean
build:
	swift build $(PLIST_FLAGS)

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
