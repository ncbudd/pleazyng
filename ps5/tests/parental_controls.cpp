// SPDX-License-Identifier: GPL-3.0-or-later
#include <cassert>
#include <string>
#include "../native/parental_controls.hpp"

int main(){
    using namespace plz::parental;
    for(const auto& sample:std::array<std::pair<const char*,int>,17>{{
        {"G",0},{"TV-Y7",7},{"PG",7},{"PG-13",13},{"TV-14",13},
        {"R",16},{"TV-MA",18},{"NC-17",18},{"FSK 16",16},{"MA 15+",16},
        {"18+",18},{"Rated R",16},{"TV-14 (US)",13},{"R18+",18},
        {"Rated 12",12},{"Mature audiences",18},{"Child appropriate",0}
    }})assert(rank(sample.first)==sample.second);
    for(const char *sample:{"","NR","Not Rated","Unrated","Unknown","made-up"})
        assert(rank(sample)<0);
    assert(allowed("PG",13,true));
    assert(!allowed("R",13,true));
    assert(allowed("R",16,true));
    assert(!allowed("Unknown",18,true));
    assert(allowed("Unknown",18,false));

    std::array<unsigned char,16> salt{};
    for(size_t i=0;i<salt.size();++i)salt[i]=static_cast<unsigned char>(i*7+3);
    std::array<unsigned char,18> buffer{};
    buffer.fill(0xa5);
    assert(decodeBase64("AwoRGB8mLTQ7QklQV15lbA==",buffer.data(),salt.size()));
    assert(std::equal(salt.begin(),salt.end(),buffer.begin()));
    assert(buffer[16]==0xa5 && buffer[17]==0xa5);
    const auto unchanged=buffer;
    assert(!decodeBase64("AwoRGB8mLTQ7QklQV15lbAAB",buffer.data(),salt.size()));
    assert(!decodeBase64(std::string(128,'A'),buffer.data(),salt.size()));
    assert(buffer==unchanged);
    const auto hash=hashWithSalt("0246",salt);
    assert(hash=="pbkdf2-sha256:210000:AwoRGB8mLTQ7QklQV15lbA==:gL0V3/WuChQ2KRJ1JJLlLSsmfsoy8yYrkFFpoufgT/4=");
    assert(verifyPin("0246",hash));
    assert(!verifyPin("0247",hash));
    assert(!verifyPin("246",hash));
    assert(verifyPin("0246","6ba776b9001f67eb56e8a0612b7bb553869407f53cd250093823e7ce79594daa"));
    assert(!verifyPin("0247","6ba776b9001f67eb56e8a0612b7bb553869407f53cd250093823e7ce79594daa"));
    assert(!verifyPin("0246","pbkdf2-sha256:210000:bad:bad"));
    assert(!verifyPin("0246","pbkdf2-sha256:1:AA==:AA=="));
    assert(!hashWithSalt("24x6",salt).size());
}
