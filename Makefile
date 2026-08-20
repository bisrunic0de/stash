.PHONY: all deps libarchive project build run test l10n clean

APP := build/Build/Products/Debug/Stash.app

all: deps libarchive project build

deps:
	@command -v xcodegen >/dev/null || brew install xcodegen

libarchive: Vendor/libarchive/lib/libarchive.a

Vendor/libarchive/lib/libarchive.a:
	./scripts/build-libarchive.sh

project: Stash.xcodeproj

Stash.xcodeproj: project.yml
	xcodegen generate

build:
	xcodebuild -project Stash.xcodeproj -scheme Stash -configuration Debug \
		-derivedDataPath build build

run: build
	open $(APP)

test: libarchive
	./scripts/run-tests.sh
	./scripts/check-localization.sh

l10n:
	./scripts/check-localization.sh

clean:
	rm -rf build Stash.xcodeproj Vendor/libarchive Vendor/.build
