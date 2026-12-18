include $(GNUSTEP_MAKEFILES)/common.make

TOOL_NAME = INKTests
INKTests_OBJC_FILES = INKTests.m $(wildcard ../Source/*.m)
INKTests_TOOL_LIBS = $(GUI_LIBS)
ADDITIONAL_INCLUDE_DIRS += -I../Source
ADDITIONAL_OBJCFLAGS += -fobjc-arc -Wall -Wno-unused-parameter

include $(GNUSTEP_MAKEFILES)/tool.make
