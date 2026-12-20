include $(GNUSTEP_MAKEFILES)/common.make

TOOL_NAME = INKTests
INKTests_OBJC_FILES = INKTests.m ../Examples/INKStepItem.m ../Examples/INKRedactItem.m $(wildcard ../Source/*.m)
INKTests_TOOL_LIBS = $(GUI_LIBS)
ADDITIONAL_INCLUDE_DIRS += -I../Source -I../Examples
ADDITIONAL_OBJCFLAGS += -fobjc-arc -Wall -Wno-unused-parameter
# InkKit's sources are compiled in, not linked from its DLL.
ADDITIONAL_CPPFLAGS += -DINK_STATIC

include $(GNUSTEP_MAKEFILES)/tool.make
