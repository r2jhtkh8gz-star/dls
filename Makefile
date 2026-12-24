TARGET := iphone:clang:latest:15.0
INSTALL_TARGET_PROCESSES = SpringBoard

include $(THEOS)/makefiles/common.mk

TWEAK_NAME = MonMenu

MonMenu_FILES = Tweak.x
MonMenu_CFLAGS = -fobjc-arc
MonMenu_FRAMEWORKS = UIKit Foundation
MonMenu_USE_SUBSTRATE = 0

include $(THEOS_MAKE_PATH)/tweak.mk
