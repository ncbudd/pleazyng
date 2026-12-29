#include "ui/fonts.hpp"
#include "pleazyng/localization.hpp"

#include <cassert>
#include <cmath>
#include <fstream>
#include <iterator>
#include <string>

static float currentScale=1.f;
extern "C" float pleazyng_text_scale(){return currentScale;}

int main(int argc,char** argv){
    assert(argc==2);
    std::ifstream input(argv[1],std::ios::binary);
    std::string bytes((std::istreambuf_iterator<char>(input)),{});
    assert(!bytes.empty());
    hui::gfx::Font font;
    assert(font.load(bytes));
    hui::ui::FontRef ref{&font,0};

    const std::string sample="Pleazyng accessibility text size";
    currentScale=1.f;
    const float standard=ref.measure(sample,22.f);
    currentScale=1.2f;
    const float large=ref.measure(sample,22.f);
    currentScale=1.4f;
    const float larger=ref.measure(sample,22.f);
    assert(standard>0.f && std::abs(large/standard-1.2f)<0.01f);
    assert(std::abs(larger/standard-1.4f)<0.01f);

    const std::string phrase="CHOOSE A STREAM";
    const std::string localized=plz::i18n::text(phrase,"fr");
    assert(localized!="CHOOSE A STREAM" && localized.find(" ")!=std::string::npos);
    assert(plz::i18n::text(phrase,"en")==phrase);
    const std::string dynamicTitle="Feature title from media metadata";
    assert(plz::i18n::text(dynamicTitle,"fr")==dynamicTitle);

    const std::string fitted=ref.fit(sample,22.f,110.f);
    assert(!fitted.empty() && ref.measure(fitted,22.f)<=110.1f);
    for(const auto& line:ref.wrap(sample+" for a console screen",22.f,220.f))
        assert(ref.measure(line,22.f)<=220.1f);
}
