TARGET := iphone:clang:latest:15.0
ARCHS = arm64
include $(THEOS)/makefiles/common.mk

TWEAK_NAME = MonMenu
MonMenu_FILES = Tweak.x
MonMenu_CFLAGS = -fobjc-arc -Wno-deprecated-declarations
MonMenu_FRAMEWORKS = UIKit QuartzCore

include $(THEOS_MAKE_PATH)/tweak.mk
