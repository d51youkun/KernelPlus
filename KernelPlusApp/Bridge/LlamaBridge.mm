// KernelPlus — llama.cpp C API wrapper (Objective-C++)
#import "LlamaBridge.h"
#include <llama.h>
#include <atomic>
#include <string>
#include <vector>
#include <sys/sysctl.h>

// Performance-core count (M-series P-cores) for decode threads;
// falls back to total logical cores when the sysctl is unavailable.
static int32_t KPPerformanceCores(void) {
    int v = 0; size_t sz = sizeof(v);
    if (sysctlbyname("hw.perflevel0.physicalcpu", &v, &sz, NULL, 0) == 0 && v > 0) return (int32_t)v;
    return (int32_t)[[NSProcessInfo processInfo] activeProcessorCount];
}

static NSErrorDomain const KPErrorDomain = @"com.kernelplus.LlamaError";

@implementation LlamaBridge {
    llama_model *_model;
    llama_context *_ctx;
    dispatch_queue_t _queue;
    std::atomic<bool> _cancel;
    std::vector<llama_token> _kvTokens; // tokens currently represented in the KV cache
    int32_t _contextLength, _nGpuLayers, _topK, _maxNewTokens;
    float _temperature, _topP;
}
+ (void)initializeBackend { llama_backend_init(); }
+ (void)freeBackend { llama_backend_free(); }
- (instancetype)init {
    if (self = [super init]) {
        _model = nullptr; _ctx = nullptr;
        _queue = dispatch_queue_create("com.kernelplus.llama", DISPATCH_QUEUE_SERIAL);
        _cancel = false;
        _contextLength = 4096; _nGpuLayers = 99;
        _temperature = 0.7f; _topK = 40; _topP = 0.95f; _maxNewTokens = 1024;
    }
    return self;
}
- (void)dealloc { [self unloadModel]; }
- (BOOL)isModelLoaded { return _model != nullptr; }
- (int32_t)contextLength { return _contextLength; } - (void)setContextLength:(int32_t)v { _contextLength = v; }
- (int32_t)nGpuLayers { return _nGpuLayers; } - (void)setNGpuLayers:(int32_t)v { _nGpuLayers = v; }
- (float)temperature { return _temperature; } - (void)setTemperature:(float)v { _temperature = v; }
- (int32_t)topK { return _topK; } - (void)setTopK:(int32_t)v { _topK = v; }
- (float)topP { return _topP; } - (void)setTopP:(float)v { _topP = v; }
- (int32_t)maxNewTokens { return _maxNewTokens; } - (void)setMaxNewTokens:(int32_t)v { _maxNewTokens = v; }
- (nullable NSString *)modelDescription {
    if (!_model) return nil;
    char buf[256] = {0}; llama_model_desc(_model, buf, sizeof(buf));
    return [NSString stringWithUTF8String:buf];
}
- (BOOL)loadModelFromPath:(NSString *)path error:(NSError **)error {
    [self unloadModel];
    llama_model_params mp = llama_model_default_params();
    mp.n_gpu_layers = _nGpuLayers;
    _model = llama_model_load_from_file(path.UTF8String, mp);
    if (!_model) {
        if (error) *error = [NSError errorWithDomain:KPErrorDomain code:100 userInfo:@{NSLocalizedDescriptionKey: [NSString stringWithFormat:@"モデルの読み込みに失敗しました: %@", path.lastPathComponent]}];
        return NO;
    }
    llama_context_params cp = llama_context_default_params();
    cp.n_ctx = (uint32_t)_contextLength;
    cp.n_batch = 2048; cp.n_ubatch = 512;
    cp.n_threads = KPPerformanceCores();
    cp.n_threads_batch = (int32_t)[[NSProcessInfo processInfo] activeProcessorCount];
    cp.flash_attn_type = LLAMA_FLASH_ATTN_TYPE_ENABLED;
    cp.offload_kqv = true;
    _kvTokens.clear();
    _ctx = llama_new_context_with_model(_model, cp);
    if (!_ctx) {
        llama_model_free(_model); _model = nullptr;
        if (error) *error = [NSError errorWithDomain:KPErrorDomain code:101 userInfo:@{NSLocalizedDescriptionKey: @"コンテキストの初期化に失敗しました"}];
        return NO;
    }
    return YES;
}
- (void)unloadModel {
    _cancel = true;
    if (_queue) dispatch_sync(_queue, ^{});
    _cancel = false;
    _kvTokens.clear();
    if (_ctx) { llama_free(_ctx); _ctx = nullptr; }
    if (_model) { llama_model_free(_model); _model = nullptr; }
}
- (void)cancelGeneration { _cancel = true; }
- (void)generateFromMessages:(NSArray<NSDictionary<NSString *, NSString *> *> *)messages tokenCallback:(LlamaTokenCallback)callback {
    if (!_model || !_ctx) {
        callback(nil, YES, [NSError errorWithDomain:KPErrorDomain code:104 userInfo:@{NSLocalizedDescriptionKey: @"モデルが読み込まれていません"}]);
        return;
    }
    _cancel = false;
    dispatch_async(_queue, ^{ [self runGeneration:messages callback:callback]; });
}
- (void)runGeneration:(NSArray<NSDictionary<NSString *, NSString *> *> *)messages callback:(LlamaTokenCallback)callback {
    const struct llama_vocab *vocab = llama_model_get_vocab(_model);
    std::vector<std::string> roles, contents;
    std::vector<llama_chat_message> chat;
    for (NSDictionary *m in messages) {
        roles.push_back(std::string([m[@"role"] UTF8String] ?: ""));
        contents.push_back(std::string([m[@"content"] UTF8String] ?: ""));
    }
    for (size_t i = 0; i < roles.size(); i++) chat.push_back({roles[i].c_str(), contents[i].c_str()});
    std::string prompt;
    const char *tmpl = llama_model_chat_template(_model, nullptr);
    int32_t cap = 8192; std::vector<char> buf(cap);
    int32_t needed = tmpl ? llama_chat_apply_template(tmpl, chat.data(), chat.size(), true, buf.data(), cap) : -1;
    if (needed > cap) { buf.resize(needed + 1); needed = llama_chat_apply_template(tmpl, chat.data(), chat.size(), true, buf.data(), needed); }
    if (needed > 0) prompt.assign(buf.data(), (size_t)needed);
    else { // ChatML fallback (spec default)
        for (size_t i = 0; i < roles.size(); i++) prompt += "<|im_start|>" + roles[i] + "\n" + contents[i] + "<|im_end|>\n";
        prompt += "<|im_start|>assistant\n";
    }
    int32_t nCtx = (int32_t)llama_n_ctx(_ctx);
    std::vector<llama_token> tokens(nCtx);
    int32_t n = llama_tokenize(vocab, prompt.c_str(), (int32_t)prompt.size(), tokens.data(), (int32_t)tokens.size(), true, true);
    if (n < 0) { callback(nil, YES, [NSError errorWithDomain:KPErrorDomain code:102 userInfo:@{NSLocalizedDescriptionKey: @"トークナイズに失敗しました"}]); return; }
    tokens.resize(n);
    // KV prefix reuse: keep the longest token prefix already present in
    // the KV cache from the previous generation and decode only the
    // suffix, so follow-up messages start generating almost instantly
    // instead of re-processing the whole conversation history.
    size_t prefix = 0;
    while (prefix < tokens.size() && prefix < _kvTokens.size() && tokens[prefix] == _kvTokens[prefix]) prefix++;
    if (prefix == tokens.size()) prefix = tokens.size() - 1; // keep >= 1 token to decode (logits)
    llama_memory_t mem = llama_get_memory(_ctx);
    if (prefix == 0 || !llama_memory_seq_rm(mem, 0, (llama_pos)prefix, -1)) {
        llama_memory_clear(mem, true);
        prefix = 0;
    }
    llama_batch batch = llama_batch_get_one(tokens.data() + prefix, (int32_t)(tokens.size() - prefix));
    if (llama_decode(_ctx, batch) != 0) { callback(nil, YES, [NSError errorWithDomain:KPErrorDomain code:103 userInfo:@{NSLocalizedDescriptionKey: @"プロンプトのデコードに失敗しました"}]); return; }
    _kvTokens = tokens;
    llama_sampler *smpl = llama_sampler_chain_init(llama_sampler_chain_default_params());
    llama_sampler_chain_add(smpl, llama_sampler_init_top_k(_topK));
    llama_sampler_chain_add(smpl, llama_sampler_init_top_p(_topP, 1));
    llama_sampler_chain_add(smpl, llama_sampler_init_temp(_temperature));
    llama_sampler_chain_add(smpl, llama_sampler_init_dist(LLAMA_DEFAULT_SEED));
    int32_t nCur = n, remaining = _maxNewTokens;
    std::string pending;
    while (nCur < nCtx && remaining > 0 && !_cancel.load()) {
        llama_token tok = llama_sampler_sample(smpl, _ctx, -1);
        if (llama_vocab_is_eog(vocab, tok)) break;
        char piece[256] = {0};
        int32_t len = llama_token_to_piece(vocab, tok, piece, (int32_t)sizeof(piece) - 1, 0, false);
        if (len < 0) { std::vector<char> big(-len + 1, 0); len = llama_token_to_piece(vocab, tok, big.data(), (int32_t)big.size() - 1, 0, false); if (len > 0) pending.append(big.data(), (size_t)len); }
        else if (len > 0) pending.append(piece, (size_t)len);
        NSString *s = [NSString stringWithUTF8String:pending.c_str()];
        if (s) { callback(s, NO, nil); pending.clear(); }
        batch = llama_batch_get_one(&tok, 1);
        if (llama_decode(_ctx, batch) != 0) break;
        _kvTokens.push_back(tok);
        nCur++; remaining--;
    }
    if (!pending.empty()) { NSString *s = [NSString stringWithUTF8String:pending.c_str()]; if (s) callback(s, NO, nil); }
    llama_sampler_free(smpl);
    callback(nil, YES, nil);
}
@end
