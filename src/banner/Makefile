TARGET := iphone:clang:11.4:7.0
ARCHS := arm64

include $(THEOS)/makefiles/common.mk

TWEAK_NAME = AirBanner7
AirBanner7_FILES = banner_core.c Tweak.m
AirBanner7_FRAMEWORKS = UIKit Foundation AudioToolbox CoreGraphics QuartzCore
AirBanner7_CFLAGS = -fobjc-arc -fno-objc-exceptions -fno-exceptions -fno-threadsafe-statics -Wno-expansion-to-defined -Wno-deprecated-declarations

include $(THEOS_MAKE_PATH)/tweak.mk
