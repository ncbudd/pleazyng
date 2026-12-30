# SPDX-License-Identifier: GPL-3.0-or-later
# Switch 2 (kaiHEN) console media probe. On a console with the ounce devkit
# this builds pleazyng-switch2.nro; on a host it compiles the same probe
# against the shared capability model so CI checks the probe decisions.

APP_TITLE := Pleazyng Switch 2 probe
APP_AUTHOR := Pleazyng
APP_VERSION := 1.0.0
TARGET := pleazyng-switch2-probe
BUILDDIR := build
LIBS := -lounce -lvulkan
INCLUDES := -I../common

SOURCES := switch2_probe.cpp
CXXFLAGS := -std=c++17 -O2 -Wall -Wextra -Werror

include $(DEVKITPRO)/libounce/switch2_rules

.PHONY: all
all: $(TARGET).nro

.PHONY: host
host:
	$(CXX) $(CXXFLAGS) -I../common switch2_probe.cpp ../common/console_caps.cpp -o $(TARGET)-host
	$(MAKE) -C ../tests host

.PHONY: clean
clean:
	rm -rf $(BUILDDIR) $(TARGET).nro $(TARGET)-host