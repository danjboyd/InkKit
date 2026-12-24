# InkKit: build with gnustep-make.
#   make                 shared library (obj/libInkKit.so) and headers
#   make shared=no       static library (obj/libInkKit.a)
#   make check           builds and runs the tests (needs a display: X11 or Xvfb)
#   make check-guide     compiles and runs the samples in Docs/GUIDE.md (needs a display)
#   make install         installs the library and <InkKit/...> headers

include $(GNUSTEP_MAKEFILES)/common.make

PACKAGE_NAME = InkKit
# The version main is heading for; set it to the tag's version in the commit that gets tagged.
VERSION = 0.3.0

LIBRARY_NAME = libInkKit
libInkKit_OBJC_FILES = $(wildcard Source/*.m)
libInkKit_HEADER_FILES_DIR = Source
libInkKit_HEADER_FILES = $(notdir $(wildcard Source/*.h))
libInkKit_HEADER_FILES_INSTALL_DIR = InkKit
libInkKit_LIBRARIES_DEPEND_UPON = $(GUI_LIBS) $(FND_LIBS) $(OBJC_LIBS)
ADDITIONAL_OBJCFLAGS += -fobjc-arc -Wall -Wno-unused-parameter
ifeq ($(shared),no)
ADDITIONAL_CPPFLAGS += -DINK_STATIC
endif

include $(GNUSTEP_MAKEFILES)/library.make

# gnustep-make defines check:: itself, so ours must be a double-colon rule too.
check:: all
	$(MAKE) -C Tests
	./Tests/obj/INKTests

# Compiles and runs the samples in Docs/GUIDE.md.
check-guide:
	$(MAKE) -C Tests -f Guide.make
	./Tests/obj/GuideTests

.PHONY: check-guide
