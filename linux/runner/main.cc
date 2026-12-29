#include "mpv/ps5_dv_check.h"
#include "my_application.h"

int main(int argc, char** argv) {
  const char* ps5 = std::getenv("PLEAZYNG_PS5_LINUX");
  if (argc == 2 && ps5 && !std::strcmp(ps5, "1")) {
    if (!std::strcmp(argv[1], "--check-hdr-fallback")) return mpv::ps5_check::Run(false, true);
    if (!std::strcmp(argv[1], "--test-hdr-fallback")) return mpv::ps5_check::Run(true, true);
    if (!std::strcmp(argv[1], "--check-dolby-vision")) return mpv::ps5_check::Run(false);
    if (!std::strcmp(argv[1], "--test-dolby-vision")) return mpv::ps5_check::Run(true);
  }
  g_autoptr(MyApplication) app = my_application_new();
  return g_application_run(G_APPLICATION(app), argc, argv);
}
