ifeq ($(ROOTLESS),1)
THEOS_PACKAGE_SCHEME=rootless
else ifeq ($(ROOTHIDE),1)
THEOS_PACKAGE_SCHEME=roothide
endif

DEBUG=0
FINALPACKAGE=1
ARCHS = arm64
PACKAGE_VERSION = 1.6.4
TARGET := iphone:clang:latest:14.0

include $(THEOS)/makefiles/common.mk

TWEAK_NAME = YTLite
$(TWEAK_NAME)_FRAMEWORKS = UIKit Foundation SystemConfiguration Photos UniformTypeIdentifiers AVFoundation
$(TWEAK_NAME)_CFLAGS = -fobjc-arc -Wno-error=misleading-indentation -Wno-error=deprecated-declarations -Wno-error -DTWEAK_VERSION=$(PACKAGE_VERSION) -I.
$(TWEAK_NAME)_FILES = $(wildcard *.x Utils/*.m)

include $(THEOS_MAKE_PATH)/tweak.mk

# AppNext guest has no /Library/Frameworks/CydiaSubstrate; the bundled
# framework is resolved via @rpath (like every other injected tweak).
after-stage::
	find $(THEOS_STAGING_DIR) -name 'YTLite.dylib' -exec install_name_tool -change /Library/Frameworks/CydiaSubstrate.framework/CydiaSubstrate @rpath/CydiaSubstrate.framework/CydiaSubstrate {} \; || true
