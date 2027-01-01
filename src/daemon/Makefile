TARGET ?= iphone:clang:11.4:7.0
ARCHS ?= arm64

include $(THEOS)/makefiles/common.mk

TOOL_NAME = airbanner7d
airbanner7d_FILES = main.m
airbanner7d_FRAMEWORKS = Foundation
airbanner7d_CFLAGS = -I. -fno-exceptions -Wno-expansion-to-defined -Wno-deprecated-declarations
airbanner7d_OBJCFLAGS = -fobjc-arc -fno-objc-exceptions -fno-threadsafe-statics
airbanner7d_CODESIGN_FLAGS = -Sentitlements.plist
airbanner7d_INSTALL_PATH = /usr/local/bin

include $(THEOS_MAKE_PATH)/tool.mk
