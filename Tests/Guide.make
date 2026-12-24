# Docs/GUIDE.md's Objective-C samples, extracted in order, compiled and run:
#   make check-guide     (from the repository root; needs a display: X11 or Xvfb)
# gnustep-make runs make again on $(MAKEFILE_NAME), GNUmakefile unless set, which here would
# build INKTests: name this file.
MAKEFILE_NAME = Guide.make

include $(GNUSTEP_MAKEFILES)/common.make

TOOL_NAME = GuideTests
GuideTests_OBJC_FILES = GuideTests.m $(wildcard ../Source/*.m)
GuideTests_TOOL_LIBS = $(GUI_LIBS)
ADDITIONAL_INCLUDE_DIRS += -I../Source -Iobj
ADDITIONAL_OBJCFLAGS += -fobjc-arc -Wall -Wno-unused-parameter
# InkKit's sources are compiled in, not linked from its DLL.
ADDITIONAL_CPPFLAGS += -DINK_STATIC

include $(GNUSTEP_MAKEFILES)/tool.make

before-all:: obj/GuideSamples.inc

obj/GuideSamples.inc: ../Docs/GUIDE.md
	@mkdir -p obj
	awk '/^```objc/ {on = 1; next} /^```/ {on = 0} on' $< > $@
