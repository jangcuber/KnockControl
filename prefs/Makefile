ARCHS = arm64 arm64e
TARGET = iphone:clang:16.5:15.0
THEOS_PACKAGE_SCHEME ?= rootless

include $(THEOS)/makefiles/common.mk

BUNDLE_NAME = KnockControlPrefs

KnockControlPrefs_FILES = KnockControlPrefsListController.m
KnockControlPrefs_FRAMEWORKS = Foundation UIKit CoreFoundation
KnockControlPrefs_PRIVATE_FRAMEWORKS = Preferences
KnockControlPrefs_INSTALL_PATH = /Library/PreferenceBundles
KnockControlPrefs_RESOURCE_DIRS = Resources
KnockControlPrefs_CFLAGS = -fobjc-arc

include $(THEOS_MAKE_PATH)/bundle.mk
