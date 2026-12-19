/*
 * InkKit - freehand ink and markup for AppKit and GNUstep canvases.
 * Copyright (C) 2025-2026 Daniel Boyd
 *
 * This library is free software; you can redistribute it and/or
 * modify it under the terms of the GNU Lesser General Public
 * License as published by the Free Software Foundation; either
 * version 2.1 of the License, or (at your option) any later version.
 *
 * This library is distributed in the hope that it will be useful,
 * but WITHOUT ANY WARRANTY; without even the implied warranty of
 * MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the GNU
 * Lesser General Public License for more details.
 *
 * You should have received a copy of the GNU Lesser General Public
 * License along with this library; if not, write to the Free Software
 * Foundation, Inc., 51 Franklin Street, Fifth Floor, Boston, MA
 * 02110-1301 USA.
 *
 * SPDX-License-Identifier: LGPL-2.1-or-later
 */
#import <Foundation/Foundation.h>

// INK_EXPORT marks InkKit's public functions and constants.
// On Windows, GNUstep's FOUNDATION_EXPORT means "import from a DLL", which is wrong inside InkKit
// itself and in programs that compile InkKit's sources in (the tests and the demo).
//   - Building InkKit's DLL: gnustep-make defines BUILD_libInkKit_DLL, so export.
//   - Static build, or InkKit's sources compiled into a program: define INK_STATIC.
//   - A program linking InkKit's DLL: import.
#if defined(_WIN32) && defined(GNUSTEP)
#  if defined(BUILD_libInkKit_DLL)
#    define INK_EXPORT extern __declspec(dllexport)
#  elif defined(INK_STATIC)
#    define INK_EXPORT extern
#  else
#    define INK_EXPORT extern __declspec(dllimport)
#  endif
#else
#  define INK_EXPORT FOUNDATION_EXPORT
#endif
