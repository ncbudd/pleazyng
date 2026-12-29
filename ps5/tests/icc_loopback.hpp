// SPDX-License-Identifier: GPL-3.0-or-later
// Exercise the unmodified MMIO path across a real process boundary.
// The fake controller can see only the two shared regions.
#pragma once
#ifdef __linux__
#include <cassert>
#include <signal.h>
#include <sys/mman.h>
#include <sys/wait.h>
#include <unistd.h>
#include <new>
namespace fixture {
class Loopback {
    using Page=plzdv::icc::Page;
    using Signals=plzdv::icc::Signals;
    struct Shared {Page page; Signals signals;};
    static Shared *allocate(){
        void *p=mmap(nullptr,sizeof(Shared),PROT_READ|PROT_WRITE,MAP_SHARED|MAP_ANONYMOUS,-1,0);
        assert(p!=MAP_FAILED);
        return new(p) Shared{};
    }
    Shared *memory=allocate();
    plzdv::icc::Arbiter bus{memory->page,memory->signals,65534};
    static void unexpected(void*,const uint8_t*,size_t){assert(false);}
    static void release(void *opaque,uint64_t generation,bool clean){
        assert(generation==2 && clean);
        ++static_cast<Loopback*>(opaque)->returns;
    }
    static bool accept(volatile Shared& block,unsigned index,pid_t parent){
        using namespace plzdv;
        auto& tx=block.page.tx;
        auto& rx=block.page.rx;
        // No status interrupt. The port must observe the written flag.
        while(!tx.written || block.signals.ring!=1){
            if(getppid()!=parent)return false;
            // The second mute waits for the whole movie.
            usleep(index==3?1000:50);
        }
        __atomic_thread_fence(__ATOMIC_ACQUIRE);
        uint8_t raw[128];
        for(size_t i=0;i<sizeof(raw);i++)raw[i]=tx.data[i];
        unsigned size=raw[8]+256u*raw[9];
        if(tx.read || rx.written || size>sizeof(raw) || size<32 || !icc::valid(raw,size) ||
           raw[1]!=16 || raw[2] || raw[3] || icc::read16(raw+6)!=uint16_t(65534+index))return false;
        const auto cmd=index==1 || index==4?*HdmiCommand::make(Converter::Flava3,97,index==1):
                                              HdmiCommand::muteFlava(index!=2);
        if(size!=std::max(size_t(32),cmd.size()) ||
           !std::equal(raw+12,raw+cmd.size(),cmd.bytes()+12))return false;
        for(size_t i=cmd.size();i<size;i++)if(raw[i])return false;
        block.signals.ring=0;
        tx.written=0;
        tx.read=1;
        uint8_t answer[32]={0x42,16,0,0x40,3,0,raw[6],raw[7],32};
        unsigned sum=0;
        for(auto byte:answer)sum+=byte;
        answer[10]=uint8_t(sum);answer[11]=uint8_t(sum>>8);
        for(size_t i=0;i<32;i++)rx.data[i]=answer[i];
        rx.read=0;
        __atomic_thread_fence(__ATOMIC_RELEASE);
        rx.written=1;
        return true;
    }
public:
    plzdv::icc::DisplayArbiter port{bus,this,unexpected,release};
    unsigned returns=0;
    void expectHandback(pid_t pid,const plzdv::icc::Report& report)const{
        // Reap even if the sender ended early and the peer is still waiting.
        if(pid>0 && (report.sent!=5 || report.replies!=5))kill(pid,SIGTERM);
        int status=0;
        assert(waitpid(pid,&status,0)==pid && WIFEXITED(status) && !WEXITSTATUS(status));
        assert(report.sent==5 && report.replies==5 && report.polled==5 && report.lastId==2);
        assert(report.error==plzdv::icc::Failure::None && returns==1);
    }
    ~Loopback(){munmap(memory,sizeof(Shared));}
    pid_t start(unsigned timeoutSeconds=15){
        const pid_t parent=getpid();
        int gate[2];
        assert(!pipe(gate));
        auto pid=fork();
        assert(pid>=0);
        if(!pid){
            close(gate[0]);
            alarm(timeoutSeconds);
            if(write(gate[1],"R",1)!=1)_exit(3);
            close(gate[1]);
            for(unsigned i=0;i<5;i++)if(!accept(*memory,i,parent))_exit(4);
            auto& block=*static_cast<volatile Shared*>(memory);
            while(block.signals.ring!=2){
                if(getppid()!=parent)_exit(6);
                usleep(50);
            }
            _exit(block.page.rx.written || !block.page.rx.read?5:0);
        }
        close(gate[1]);
        char ready=0;
        assert(read(gate[0],&ready,1)==1 && ready=='R');
        close(gate[0]);
        return pid;
    }
};
}
#endif
