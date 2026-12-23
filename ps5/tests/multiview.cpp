// SPDX-License-Identifier: GPL-3.0-or-later
#include "../native/multiview.hpp"
#include <cassert>
int main(int argc, char** argv){
    assert(argc==3);
    plz::Mosaic grid;
    assert(!grid.open({argv[1]}));
    assert(grid.open({argv[1],argv[2]}));
    assert(!grid.open({argv[1],argv[2]}));
    for(int i=0;i<200 && (!grid.ready(0)||!grid.ready(1));i++)
        std::this_thread::sleep_for(std::chrono::milliseconds(10));
    assert(grid.ready(0) && grid.ready(1));
    grid.move(-1);
    assert(grid.focus==1);
    auto pixels=grid.draw();
    auto red=pixels[135*960+240],blue=pixels[135*960+720];
    assert((red&255)>220 && ((red>>16)&255)<32);
    assert((blue&255)<32 && ((blue>>16)&255)>220);
    grid.close();
    assert(!grid.active && !grid.draw());
}
