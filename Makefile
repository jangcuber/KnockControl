ARCHS = arm64 arm64e
TARGET = iphone:clang:16.5:15.0
THEOS_PACKAGE_SCHEME ?= rootless

include $(THEOS)/makefiles/common.mk

TWEAK_NAME = KnockControl

KnockControl_FILES = Tweak.x
KnockControl_CFLAGS = -fobjc-arc
KnockControl_FRAMEWORKS = UIKit Foundation CoreGraphics AudioToolbox

include $(THEOS_MAKE_PATH)/tweak.mk
SUBPROJECTS += prefs
include $(THEOS_MAKE_PATH)/aggregate.mk
