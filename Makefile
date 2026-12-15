APP_NAME  = Squire
BUILD_DIR = .build/release
APP_BUNDLE = $(APP_NAME).app
CONTENTS  = $(APP_BUNDLE)/Contents
MACOS     = $(CONTENTS)/MacOS
CERT_NAME = SquireDev
DIST_DIR  = dist
ARCH      = $(shell uname -m)
ZIP_NAME  = $(APP_NAME)-macOS-$(ARCH).zip

# Emoji & Symbols data source: pinned npm tarball, verified by its registry shasum.
EMOJIBASE_VERSION = 18.0.0
EMOJIBASE_SHA1    = a64ddfa7579ea27a90c0b7728ff8054bdab199eb
EMOJIBASE_DIR     = .build/emojibase-data-$(EMOJIBASE_VERSION)
EMOJIBASE_TGZ     = $(EMOJIBASE_DIR).tgz

# Other Symbols names and keywords: CLDR annotations, pinned the same way.
CLDR_VERSION = 49.0.0
CLDR_SHA1    = f12f477e5f5180e44596853586169b1cd91ba1c8
CLDR_DIR     = .build/cldr-annotations-full-$(CLDR_VERSION)
CLDR_TGZ     = $(CLDR_DIR).tgz

.PHONY: build app run clean icon install data

build:
	swift build -c release

icon:
	swift scripts/generate_icon.swift

# Regenerates Resources/emoji.json. The result is committed, so normal builds need no network.
data:
	mkdir -p $(EMOJIBASE_DIR)
	curl -fsSL -o $(EMOJIBASE_TGZ) https://registry.npmjs.org/emojibase-data/-/emojibase-data-$(EMOJIBASE_VERSION).tgz
	echo "$(EMOJIBASE_SHA1)  $(EMOJIBASE_TGZ)" | shasum -a 1 -c -
	tar -xzf $(EMOJIBASE_TGZ) -C $(EMOJIBASE_DIR)
	mkdir -p $(CLDR_DIR)
	curl -fsSL -o $(CLDR_TGZ) https://registry.npmjs.org/cldr-annotations-full/-/cldr-annotations-full-$(CLDR_VERSION).tgz
	echo "$(CLDR_SHA1)  $(CLDR_TGZ)" | shasum -a 1 -c -
	tar -xzf $(CLDR_TGZ) -C $(CLDR_DIR) package/annotations/en/annotations.json package/annotations/zh-Hant/annotations.json
	swift scripts/build_emoji_data.swift $(EMOJIBASE_DIR)/package $(CLDR_DIR)/package Resources/emoji.json \
		"emojibase-data $(EMOJIBASE_VERSION), CLDR $(CLDR_VERSION)"

app: build
	rm -rf $(APP_BUNDLE)
	mkdir -p $(MACOS)
	mkdir -p $(CONTENTS)/Resources
	cp $(BUILD_DIR)/$(APP_NAME) $(MACOS)/$(APP_NAME)
	cp Resources/Info.plist $(CONTENTS)/Info.plist
	@HASH=$$(git rev-parse --short=7 HEAD 2>/dev/null); \
	if [ -n "$$HASH" ]; then \
		/usr/libexec/PlistBuddy -c "Delete :GitCommitHash" $(CONTENTS)/Info.plist >/dev/null 2>&1 || true; \
		/usr/libexec/PlistBuddy -c "Add :GitCommitHash string $$HASH" $(CONTENTS)/Info.plist; \
		echo "Injected GitCommitHash=$$HASH"; \
	fi; \
	DATE=$$(git log -1 --format=%cd --date=format:'%Y%m%d' 2>/dev/null); \
	if [ -n "$$DATE" ]; then \
		/usr/libexec/PlistBuddy -c "Delete :GitCommitDate" $(CONTENTS)/Info.plist >/dev/null 2>&1 || true; \
		/usr/libexec/PlistBuddy -c "Add :GitCommitDate string $$DATE" $(CONTENTS)/Info.plist; \
		echo "Injected GitCommitDate=$$DATE"; \
	fi; \
	COUNT=$$(git rev-list --count HEAD 2>/dev/null); \
	if [ -n "$$COUNT" ]; then \
		/usr/libexec/PlistBuddy -c "Set :CFBundleVersion $$COUNT" $(CONTENTS)/Info.plist; \
		echo "Injected CFBundleVersion=$$COUNT"; \
	fi
	@if [ -f Resources/AppIcon.icns ]; then cp Resources/AppIcon.icns $(CONTENTS)/Resources/AppIcon.icns; fi
	cp Resources/emoji.json $(CONTENTS)/Resources/emoji.json
	cp THIRD_PARTY_NOTICES.md $(CONTENTS)/Resources/THIRD_PARTY_NOTICES.md
	@bash scripts/ensure_signing_cert.sh "$(CERT_NAME)" || true
	@if security find-certificate -c "$(CERT_NAME)" ~/Library/Keychains/login.keychain-db >/dev/null 2>&1; then \
		codesign --force --deep --sign "$(CERT_NAME)" $(APP_BUNDLE); \
	else \
		echo "⚠ Using ad-hoc signing (TCC permissions may not persist after rebuilds)"; \
		codesign --force --deep --sign - $(APP_BUNDLE); \
	fi

run: app
	open $(APP_BUNDLE)

install: app
	pkill -x $(APP_NAME) 2>/dev/null || true
	rm -rf /Applications/$(APP_BUNDLE)
	cp -r $(APP_BUNDLE) /Applications/$(APP_BUNDLE)
	rm -rf $(DIST_DIR)
	mkdir -p $(DIST_DIR)
	ditto -c -k --sequesterRsrc --keepParent $(APP_BUNDLE) $(DIST_DIR)/$(ZIP_NAME)
	@echo "Created $(DIST_DIR)/$(ZIP_NAME)"
	rm -rf $(APP_BUNDLE)
	open /Applications/$(APP_BUNDLE)

clean:
	rm -rf .build $(APP_BUNDLE) $(DIST_DIR)
