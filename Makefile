TARGET := iphone:clang:latest:15.0
ARCHS := arm64
INSTALL_TARGET_PROCESSES = Mindze

include $(THEOS)/makefiles/common.mk

TWEAK_NAME = MindzeTeamESP
MindzeTeamESP_FILES = MindzeTeamESP.mm
MindzeTeamESP_CFLAGS = -fobjc-arc -O2
MindzeTeamESP_FRAMEWORKS = Foundation UIKit QuartzCore CoreGraphics

include $(THEOS_MAKE_PATH)/tweak.mk
