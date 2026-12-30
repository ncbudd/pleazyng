# SPDX-License-Identifier: GPL-3.0-or-later
# The installable program is built by build.sh and its pinned devkit image.
.PHONY: all host clean
all:
	bash ../release.sh switch2

host:
	$(CXX) -std=c++17 -O2 -Wall -Wextra -Werror -I../common switch2_probe.cpp ../common/console_caps.cpp -o pleazyng-switch2-probe-host
	./pleazyng-switch2-probe-host

clean:
	rm -f pleazyng-switch2-probe-host
