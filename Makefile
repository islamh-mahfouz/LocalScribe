SHELL := /bin/bash
.DELETE_ON_ERROR:
APP := build/LocalScribe.app
SWIFT := Sources/LocalScribe
BIN := $(APP)/Contents/MacOS/LocalScribe
PY := /usr/bin/python3
DEST := $(HOME)/Applications/LocalScribe.app

.PHONY: all build install translation test test-translation dictation check clean
all: build

check:
	@test "$$(uname -sm)" = 'Darwin arm64' || { echo 'Use a native Apple Silicon Mac.'; exit 1; }
	@xcrun --find swiftc >/dev/null
	@$(PY) -c 'import sys; assert sys.version_info >= (3,9), "Python 3.9+ required"'
	@PATH='/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin' command -v ffmpeg >/dev/null || { echo 'Install FFmpeg: brew install ffmpeg'; exit 1; }

build: check $(BIN)

$(BIN): $(SWIFT)/main.swift $(SWIFT)/Info.plist Helpers/tinyasr.py Helpers/jaistranslate.py Makefile
	@mkdir -p build
	@rm -rf build/LocalScribe.iconset $(APP)
	@mkdir -p build/LocalScribe.iconset $(APP)/Contents/{MacOS,Resources/Helpers}
	xcrun swiftc -swift-version 5 -target arm64-apple-macosx13.0 -O -module-name LocalScribe $(SWIFT)/main.swift -o $(BIN)
	cp $(SWIFT)/Info.plist $(APP)/Contents/
	cp Helpers/tinyasr.py Helpers/jaistranslate.py $(APP)/Contents/Resources/Helpers/
	$(BIN) --icon "$(CURDIR)/build/LocalScribe.iconset"
	iconutil -c icns -o $(APP)/Contents/Resources/LocalScribe.icns build/LocalScribe.iconset
	codesign --force --sign - --timestamp=none $(APP)
	codesign --verify --strict $(APP)

dictation: check
	$(PY) scripts/setup.py dictation

install: build dictation
	@mkdir -p "$(HOME)/Applications"
	@test ! -e "$(DEST)" && test ! -L "$(DEST)" || { echo 'LocalScribe.app already exists. Quit and move it aside before updating.'; exit 1; }
	ditto $(APP) "$(DEST)"
	codesign --verify --strict "$(DEST)"
	@echo 'Open LocalScribe from your Applications folder.'

translation: check
	$(PY) scripts/setup.py translation

test: build dictation
	$(PY) -B -m unittest discover -s Tests -v
	bash scripts/smoke.sh $(BIN) --test

test-translation: build dictation translation
	bash scripts/smoke.sh $(BIN) --test-translate

clean:
	rm -rf build/LocalScribe.app build/LocalScribe.iconset
