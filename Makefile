.PHONY: all deps libarchive project build run test l10n dmg clean

# Derleme çıktısı bilerek projenin dışında.
#
# Bu klasör bir bulut eşitleme sağlayıcısının (iCloud Belgeler) içinde duruyor ve
# sağlayıcı her yeni dosyaya com.apple.FinderInfo özniteliği basıyor. codesign
# böyle bir paketi imzalamayı reddediyor ("resource fork, Finder information, or
# similar detritus not allowed"), yani proje içine derlemek her seferinde
# imzalamada çöküyor. Ayrıca derleme saniyede yüzlerce dosya üretip sildiği için
# eşitlemeye sokmanın hiçbir faydası yok.
#
# Başka bir yere koymak isterseniz: make DERIVED=/başka/yol
DERIVED ?= $(HOME)/Library/Developer/Xcode/DerivedData/Stash
export DERIVED

# Debug geliştirme için; dağıtım paketi Release ile kuruluyor.
CONFIGURATION ?= Debug
export CONFIGURATION

APP := $(DERIVED)/Build/Products/$(CONFIGURATION)/Stash.app

all: deps libarchive project build

deps:
	@command -v xcodegen >/dev/null || brew install xcodegen

libarchive: Vendor/libarchive/lib/libarchive.a

Vendor/libarchive/lib/libarchive.a:
	./scripts/build-libarchive.sh

project: Stash.xcodeproj

Stash.xcodeproj: project.yml
	xcodegen generate

# -destination olmadan xcodebuild "My Mac"i seçiyor ve o hedef arm64'e sabit:
# ARCHS ne derse desin tek mimari derleniyor. Genel hedef ayarın dediğini
# yaptırıyor — Intel desteği buna bağlı.
#
# Yalnızca Release'de: dağıtılan paket evrensel olmalı, ama geliştirme
# döngüsünde iki mimari derlemek süreyi boşuna ikiye katlar.
DESTINATION_Release := -destination generic/platform=macOS
DESTINATION := $(DESTINATION_$(CONFIGURATION))

build: project
	xcodebuild -project Stash.xcodeproj -scheme Stash -configuration $(CONFIGURATION) \
		$(DESTINATION) -derivedDataPath "$(DERIVED)" build

run: build
	open "$(APP)"

test: libarchive
	./scripts/run-tests.sh
	./scripts/check-localization.sh

l10n:
	./scripts/check-localization.sh

# Doğrudan indirme paketi. İmzasız çalışır; imza için SIGN_IDENTITY verin.
dmg:
	$(MAKE) build CONFIGURATION=Release
	CONFIGURATION=Release ./scripts/make-dmg.sh

clean:
	rm -rf "$(DERIVED)" Stash.xcodeproj Vendor/libarchive Vendor/.build dist
