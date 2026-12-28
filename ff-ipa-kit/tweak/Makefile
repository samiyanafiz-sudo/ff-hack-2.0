TARGET := iphone:clang:latest:14.0
ARCHS = arm64

include $(THEOS)/makefiles/common.mk

LIBRARY_NAME = FFHack
FFHack_FILES = FFMenu.m FFGame.mm
FFHack_CFLAGS = -fobjc-arc -Wall -Wextra -Wno-unused-parameter
FFHack_FRAMEWORKS = UIKit Foundation QuartzCore

include $(THEOS)/makefiles/common.mk
include $(THEOS_MAKE_PATH)/library.mk
