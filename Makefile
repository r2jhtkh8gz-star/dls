ARCHS := arm64
TARGET := iphone:clang:latest:15.0
ADDITIONAL_CFLAGS = -Wno-error

include $(THEOS)/makefiles/common.mk

TWEAK_NAME = MonMenu

MonMenu_FILES = Tweak.x
MonMenu_USE_SUBSTRATE = 0
MonMenu_CFLAGS = -fobjc-arc
MonMenu_FRAMEWORKS = UIKit Foundation Security CoreGraphics OpenGLES Photos PhotosUI ImageIO Metal UniformTypeIdentifiers

include $(THEOS_MAKE_PATH)/tweak.mk
