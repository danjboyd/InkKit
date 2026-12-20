include $(GNUSTEP_MAKEFILES)/common.make

APP_NAME = InkDemo
InkDemo_OBJC_FILES = InkDemo.m INKStepItem.m INKRedactItem.m $(wildcard ../Source/*.m)
ADDITIONAL_INCLUDE_DIRS += -I../Source
ADDITIONAL_OBJCFLAGS += -fobjc-arc -Wall -Wno-unused-parameter
# InkKit's sources are compiled in, not linked from its DLL.
ADDITIONAL_CPPFLAGS += -DINK_STATIC

include $(GNUSTEP_MAKEFILES)/application.make
