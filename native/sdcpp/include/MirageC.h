// MirageC.h — KernelPlus image-generation C bridge over stable-diffusion.cpp.
//
// Same mirage_* surface the app already uses, extended with img2img:
// mirage_gen_params can carry an init image (RGB8) plus a strength, which
// the prebuilt engine build did not expose for still images. The engine is
// now built in this repo (see native/sdcpp/) from the pinned
// haplollc/stable-diffusion.cpp fork, with every ggml symbol localized at
// link time so it cannot collide with the app's llama.cpp ggml copy.
#ifndef KP_MIRAGEC_H
#define KP_MIRAGEC_H

#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

typedef struct mirage_ctx mirage_ctx;

typedef struct {
    const char* diffusion_model_path;  // required: all-in-one GGUF or .safetensors
    const char* vae_path;              // optional
    const char* llm_path;              // optional (LLM text encoder)
    const char* t5xxl_path;            // optional
    const char* taesd_path;            // optional
} mirage_model_paths;

typedef struct {
    const char* prompt;           // required
    const char* negative_prompt;  // optional
    int32_t width;
    int32_t height;
    int32_t steps;
    float   cfg_scale;
    int64_t seed;                 // -1 = random
    int32_t batch_size;
    // img2img: tightly packed RGB8 pixels (width*height*3 bytes).
    // NULL = pure text-to-image.
    const uint8_t* init_image_pixels;
    int32_t init_image_width;
    int32_t init_image_height;
    float   strength;             // 0..1; higher = further from the init image
} mirage_gen_params;

typedef struct {
    int32_t  width;
    int32_t  height;
    int32_t  channels;  // always 4 (RGBA8)
    uint8_t* pixels;    // owned by the image; released by mirage_free_image
} mirage_image;

typedef void (*mirage_progress_cb)(int32_t step, int32_t total, float seconds, void* user_data);

mirage_ctx* mirage_ctx_create(const mirage_model_paths* paths);
void        mirage_ctx_free(mirage_ctx* ctx);
mirage_image* mirage_generate(mirage_ctx* ctx, const mirage_gen_params* params);
void        mirage_free_image(mirage_image* img);
const char* mirage_last_error(void);
const char* mirage_version(void);
void        mirage_set_progress_callback(mirage_progress_cb cb, void* user_data);

#ifdef __cplusplus
}
#endif
#endif
