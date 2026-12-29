#include "ui/fonts.hpp"

#include <cassert>
#include <cmath>
#include <fstream>
#include <iterator>
#include <string>

static float currentScale=1.f;
static const char *currentLanguage="en";
extern "C" float pleazyng_text_scale(){return currentScale;}
extern "C" const char *pleazyng_app_language(){return currentLanguage;}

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

    currentLanguage="fr";
    const float localized=ref.measure("CHOOSE A STREAM",22.f);
    currentLanguage="en";
    const float english=ref.measure("CHOOSE A STREAM",22.f);
    const std::string dynamicTitle="CHOOSE A STREAM";
    assert(std::abs(localized-english)>0.01f);
    assert(std::abs(ref.measure(dynamicTitle,22.f)-english)<0.01f);

    const std::string fitted=ref.fit(sample,22.f,110.f);
    assert(!fitted.empty() && ref.measure(fitted,22.f)<=110.1f);
    for(const auto& line:ref.wrap(sample+" for a console screen",22.f,220.f))
        assert(ref.measure(line,22.f)<=220.1f);
}
