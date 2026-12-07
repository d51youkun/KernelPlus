// KPImageC.cpp — KernelPlus image-generation bridge over stable-diffusion.cpp.
//
// Implements the mirage_* C ABI declared in include/MirageC.h, including
// img2img (init image + strength) for still images. Written against the
// public C API of the pinned haplollc/stable-diffusion.cpp fork.
// Error strings carry a "kpimg:" prefix so a shipped binary can be told
// apart from the old prebuilt engine.

#include "MirageC.h"

#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <string>

#include "stable-diffusion.h"
#include "ggml.h"

#if defined(__APPLE__)
#include <TargetConditionals.h>
#endif

struct mirage_ctx {
    sd_ctx_t* sd = nullptr;
};

namespace {

thread_local std::string g_last_error;

void set_last_error(const std::string& msg) { g_last_error = msg; }

void sd_log_trampoline(sd_log_level_t, const char* text, void*) {
    if (text) std::fprintf(stderr, "[kpimg-sd] %s", text);
}

void ggml_log_trampoline(ggml_log_level, const char* text, void*) {
    if (text) std::fprintf(stderr, "[kpimg-ggml] %s", text);
}

bool g_callbacks_installed = false;

mirage_progress_cb g_progress_cb = nullptr;
void* g_progress_user_data = nullptr;

void sd_progress_trampoline(int step, int steps, float time, void*) {
    if (g_progress_cb) g_progress_cb(step, steps, time, g_progress_user_data);
}

}  // namespace

extern "C" mirage_ctx* mirage_ctx_create(const mirage_model_paths* paths) {
    if (!paths || !paths->diffusion_model_path) {
        set_last_error("kpimg: diffusion_model_path is required");
        return nullptr;
    }
    if (!g_callbacks_installed) {
        sd_set_log_callback(sd_log_trampoline, nullptr);
        ggml_log_set(ggml_log_trampoline, nullptr);
        g_callbacks_installed = true;
    }
#if defined(__APPLE__) && TARGET_OS_IPHONE
    // Split Metal work across more command buffers so one sampling step
    // cannot trip the iOS GPU watchdog.
    setenv("GGML_METAL_N_CB", "32", 0);
#endif

    sd_ctx_params_t p;
    sd_ctx_params_init(&p);
    p.diffusion_model_path = paths->diffusion_model_path;
    if (paths->vae_path) p.vae_path = paths->vae_path;
    if (paths->llm_path) p.llm_path = paths->llm_path;
    if (paths->t5xxl_path) p.t5xxl_path = paths->t5xxl_path;
    if (paths->taesd_path) p.taesd_path = paths->taesd_path;

    // Placement proven stable on memory-capped iOS: text encoder and VAE
    // compute on CPU, weights stay in host memory (mmap), encoder weights
    // stream from disk, diffusion runs on Metal with flash attention.
    p.backend = "te=cpu,vae=cpu,controlnet=cpu";
#if defined(__APPLE__) && TARGET_OS_IPHONE
    p.params_backend = "all=cpu,te=disk";
#else
    p.params_backend = "cpu";
#endif
    p.enable_mmap = true;
    p.diffusion_flash_attn = true;
    p.diffusion_conv_direct = true;

    sd_ctx_t* sd = new_sd_ctx(&p);
    if (!sd) {
        set_last_error("kpimg: model failed to load (check path + quantization compatibility)");
        return nullptr;
    }
    auto* ctx = new mirage_ctx();
    ctx->sd = sd;
    return ctx;
}

extern "C" void mirage_ctx_free(mirage_ctx* ctx) {
    if (!ctx) return;
    if (ctx->sd) free_sd_ctx(ctx->sd);
    delete ctx;
}

extern "C" mirage_image* mirage_generate(mirage_ctx* ctx, const mirage_gen_params* params) {
    if (!ctx || !ctx->sd) {
        set_last_error("kpimg: invalid context");
        return nullptr;
    }
    if (!params || !params->prompt) {
        set_last_error("kpimg: prompt is required");
        return nullptr;
    }

    sd_img_gen_params_t g;
    sd_img_gen_params_init(&g);
    g.prompt = params->prompt;
    g.negative_prompt = params->negative_prompt ? params->negative_prompt : "";
    g.width = params->width > 0 ? params->width : 512;
    g.height = params->height > 0 ? params->height : 512;
    g.sample_params.sample_steps = params->steps > 0 ? params->steps : 8;
    g.sample_params.guidance.txt_cfg = params->cfg_scale > 0 ? params->cfg_scale : 1.0f;
    g.sample_params.sample_method = EULER_SAMPLE_METHOD;
    g.seed = params->seed;
    g.batch_count = params->batch_size > 0 ? params->batch_size : 1;

    // img2img: hand sd.cpp the init image and the denoising strength.
    // sd.cpp reads the pixel buffer synchronously inside generate_image,
    // so borrowing the caller's buffer for the call is safe.
    sd_image_t init_image{};
    if (params->init_image_pixels && params->init_image_width > 0 && params->init_image_height > 0) {
        init_image.width = static_cast<uint32_t>(params->init_image_width);
        init_image.height = static_cast<uint32_t>(params->init_image_height);
        init_image.channel = 3;
        init_image.data = const_cast<uint8_t*>(params->init_image_pixels);
        g.init_image = init_image;
        float s = params->strength;
        if (s <= 0.0f) s = 0.75f;
        if (s > 1.0f) s = 1.0f;
        g.strength = s;
    }

    sd_image_t* result = nullptr;
    int num_images = 0;
    if (!generate_image(ctx->sd, &g, &result, &num_images) || !result || num_images <= 0) {
        if (result) std::free(result);
        set_last_error("kpimg: generate_image failed");
        return nullptr;
    }

    // Normalize to RGBA8 so the Swift side has one fixed layout.
    const sd_image_t& src = result[0];
    auto* img = static_cast<mirage_image*>(std::malloc(sizeof(mirage_image)));
    if (!img) {
        set_last_error("kpimg: out of memory");
        for (int i = 0; i < num_images; ++i) std::free(result[i].data);
        std::free(result);
        return nullptr;
    }
    img->width = static_cast<int32_t>(src.width);
    img->height = static_cast<int32_t>(src.height);
    img->channels = 4;
    const size_t npix = static_cast<size_t>(src.width) * src.height;
    img->pixels = static_cast<uint8_t*>(std::malloc(npix * 4));
    if (!img->pixels) {
        std::free(img);
        set_last_error("kpimg: out of memory");
        for (int i = 0; i < num_images; ++i) std::free(result[i].data);
        std::free(result);
        return nullptr;
    }
    if (src.channel == 4) {
        std::memcpy(img->pixels, src.data, npix * 4);
    } else if (src.channel == 3) {
        for (size_t i = 0; i < npix; ++i) {
            img->pixels[i * 4 + 0] = src.data[i * 3 + 0];
            img->pixels[i * 4 + 1] = src.data[i * 3 + 1];
            img->pixels[i * 4 + 2] = src.data[i * 3 + 2];
            img->pixels[i * 4 + 3] = 255;
        }
    } else {
        std::free(img->pixels);
        std::free(img);
        for (int i = 0; i < num_images; ++i) std::free(result[i].data);
        std::free(result);
        set_last_error("kpimg: unexpected channel count from engine");
        return nullptr;
    }
    for (int i = 0; i < num_images; ++i) std::free(result[i].data);
    std::free(result);
    return img;
}

extern "C" void mirage_free_image(mirage_image* img) {
    if (!img) return;
    std::free(img->pixels);
    std::free(img);
}

extern "C" const char* mirage_last_error(void) {
    return g_last_error.c_str();
}

extern "C" const char* mirage_version(void) {
    return "kpimg-1.0.0";
}

extern "C" void mirage_set_progress_callback(mirage_progress_cb cb, void* user_data) {
    g_progress_cb = cb;
    g_progress_user_data = user_data;
    sd_set_progress_callback(cb ? sd_progress_trampoline : nullptr, nullptr);
}
