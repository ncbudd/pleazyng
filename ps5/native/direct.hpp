// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once
#include <atomic>
#include <cstdint>
#include <mutex>
#include <string>
#include <thread>
#include <vector>
#include <utility>

namespace plz {
class PcStream {
public:
    enum Phase {Idle,Waiting,Choose,Playing,Finished};
    struct State {
        Phase phase=Idle;
        std::string message;
        std::vector<std::pair<int,std::string>> choices;
        unsigned revision=0;
    };
    struct Pad {
        uint32_t keys=0;
        int lx=128,ly=128,rx=128,ry=128,lt=0,rt=0;
        bool operator==(const Pad& b)const{
            return keys==b.keys && lx==b.lx && ly==b.ly && rx==b.rx && ry==b.ry && lt==b.lt && rt==b.rt;
        }
    };
    struct Session;
private:
    State state;
    std::mutex lock;
    std::thread worker;
    std::atomic<bool> quit{false},done{true};
    std::atomic<int> selected{-1};
    std::vector<uint32_t> image;
    int width=0,height=0;
    bool fresh=false;
    Pad pad;
    void publish(Phase,std::string,std::vector<std::pair<int,std::string>> options={});
public:
    PcStream()=default;
    PcStream(const PcStream&)=delete;
    PcStream& operator=(const PcStream&)=delete;
    ~PcStream();
    // Empty host selects Steam discovery. Sunshine is always an explicit host.
    bool start(std::string directory,std::string host,int port,int audioSlot,bool fullHd);
    bool changed(unsigned version,State& value);
    void choose(int id){selected=id;}
    bool picture(std::vector<uint32_t>& dst,int& w,int& h);
    void input(Pad next);
    void stop();
    bool closing()const{return !done.load();}
};
}
