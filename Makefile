APP = CrewBar
BUNDLE = build/$(APP).app
BINARY = build/$(APP)
SOURCES = $(wildcard Sources/CrewBar/*.swift)
SIGN_DIR = $(HOME)/.crewbar-signing
SIGN_KC = $(SIGN_DIR)/signing.keychain-db
SIGN_NAME = CrewBar Local Signing

.PHONY: all build universal bundle install uninstall test signing release clean

all: bundle

# Plain swiftc keeps the build working even on minimal Command Line Tools
# installs (some are missing SwiftPM's manifest module). `swift build`
# works too if your toolchain is happy — see Package.swift.
build: $(SOURCES)
	mkdir -p build
	@# An explicit target: a newer toolchain's default can be a macOS newer than this Mac (it then won't open).
	swiftc -O -target $(shell uname -m)-apple-macos12 $(SOURCES) -o $(BINARY)

# Intel + Apple Silicon in one binary: most Touch Bar Macs (2016–2020) are Intel.
universal: $(SOURCES)
	mkdir -p build
	swiftc -O -target arm64-apple-macos12 $(SOURCES) -o build/$(APP)-arm64
	swiftc -O -target x86_64-apple-macos12 $(SOURCES) -o build/$(APP)-x86_64
	lipo -create build/$(APP)-arm64 build/$(APP)-x86_64 -output $(BINARY)

# Wrap the binary in a minimal .app bundle. macOS ties the Accessibility
# permission to the bundle's signature: with the local identity from
# ./setup-signing.sh it stays the same across rebuilds; ad-hoc it doesn't.
bundle: $(if $(BUILD_DONE),,build)
	rm -rf $(BUNDLE)
	mkdir -p $(BUNDLE)/Contents/MacOS
	mkdir -p $(BUNDLE)/Contents/Resources
	cp packaging/Info.plist $(BUNDLE)/Contents/
	cp packaging/AppIcon.icns $(BUNDLE)/Contents/Resources/
	cp $(BINARY) $(BUNDLE)/Contents/MacOS/
	@# codesign only finds identities in the search list, so add the signing
	@# keychain for this one signature and put the list back right after.
	@if [ -f "$(SIGN_KC)" ]; then \
	  orig="$$(security list-keychains -d user | tr -d '"' | xargs)"; \
	  security unlock-keychain -p "$$(cat '$(SIGN_DIR)/signing.pass')" "$(SIGN_KC)" && \
	  security list-keychains -d user -s $$orig "$(SIGN_KC)" && \
	  codesign --force --sign "$(SIGN_NAME)" $(BUNDLE); status=$$?; \
	  security list-keychains -d user -s $$orig; \
	  [ $$status -eq 0 ] && echo "Signed with $(SIGN_NAME)" || exit $$status; \
	else \
	  codesign --force --sign - $(BUNDLE) 2>/dev/null || true; \
	  echo "Ad-hoc signed (run 'make signing' to keep Accessibility across rebuilds)"; \
	fi
	@echo "Built $(BUNDLE)"

signing:
	./setup-signing.sh

install: bundle
	./install.sh

uninstall:
	./uninstall.sh

test: build
	$(BINARY) --selftest

# A download for GitHub Releases: universal app + installer, zipped.
VERSION = $(shell /usr/libexec/PlistBuddy -c "Print CFBundleShortVersionString" packaging/Info.plist)
release:
	$(MAKE) universal
	$(MAKE) bundle BUILD_DONE=1
	$(BINARY) --selftest
	rm -rf dist && mkdir -p dist/CrewBar-$(VERSION)/hooks
	cp -R $(BUNDLE) install.sh uninstall.sh README.md LICENSE dist/CrewBar-$(VERSION)/
	cp hooks/crewbar-relay.sh hooks/crewbar-statusline.sh hooks/crewbar-keepalive.sh dist/CrewBar-$(VERSION)/hooks/
	cd dist && ditto -c -k --norsrc --noextattr --keepParent CrewBar-$(VERSION) CrewBar-$(VERSION).zip
	@shasum -a 256 dist/CrewBar-$(VERSION).zip

clean:
	rm -rf .build build dist
