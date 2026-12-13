ARCHS = arm64
TARGET := iphone:clang:16.5:14.0
DEBUG = 0
FINALPACKAGE = 1

include $(THEOS)/makefiles/common.mk

TWEAK_NAME = YouTubeProExtras
$(TWEAK_NAME)_FILES = Tweak.x Translations.m
$(TWEAK_NAME)_FRAMEWORKS = UIKit Foundation Photos MediaPlayer AVFoundation
$(TWEAK_NAME)_CFLAGS = -fobjc-arc

include $(THEOS_MAKE_PATH)/tweak.mk
