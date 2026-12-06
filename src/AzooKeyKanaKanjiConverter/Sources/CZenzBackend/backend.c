#include "AZKNeuralBackend.h"

#if defined(_WIN32)
#include <windows.h>
#include <stdlib.h>

// Borrowed by load_model on this thread only. Swift clears it before leaving
// withCString; model/context handles never retain this pointer.
static _Thread_local const char *windows_gpu_device;

void azk_windows_set_gpu_device(const char *device) {
    windows_gpu_device = device;
}

// Pure matching helper: UTF-8 input, ordinal case-insensitive substring match.
// No registry, backend state, or locale-dependent case conversion is involved.
bool azk_windows_gpu_device_matches(const char *text, const char *query) {
    if (!text || !query) return false;
    if (!*query) return true;
    int text_size = MultiByteToWideChar(CP_UTF8, MB_ERR_INVALID_CHARS, text, -1, NULL, 0);
    int query_size = MultiByteToWideChar(CP_UTF8, MB_ERR_INVALID_CHARS, query, -1, NULL, 0);
    if (text_size <= 1 || query_size <= 1) return false;
    wchar_t *wide_text = malloc((size_t)text_size * sizeof(wchar_t));
    wchar_t *wide_query = malloc((size_t)query_size * sizeof(wchar_t));
    bool matches = false;
    if (wide_text && wide_query &&
        MultiByteToWideChar(CP_UTF8, MB_ERR_INVALID_CHARS, text, -1, wide_text, text_size) &&
        MultiByteToWideChar(CP_UTF8, MB_ERR_INVALID_CHARS, query, -1, wide_query, query_size)) {
        matches = FindStringOrdinal(FIND_FROMSTART, wide_text, text_size - 1,
                                    wide_query, query_size - 1, TRUE) >= 0;
    }
    free(wide_text);
    free(wide_query);
    return matches;
}

ptrdiff_t azk_windows_select_gpu_device_index(size_t count, const bool *is_gpu, const char *const *names, const char *const *descriptions, const char *query) {
    if (!query || !*query || !is_gpu || !names || !descriptions) return -1;
    for (size_t i = 0; i < count; ++i) {
        if (is_gpu[i] && (azk_windows_gpu_device_matches(names[i], query) ||
                          azk_windows_gpu_device_matches(descriptions[i], query))) {
            return (ptrdiff_t)i;
        }
    }
    return -1;
}
#endif

#if !defined(AZK_ZENZ_BACKEND_ENABLED)

const azk_neural_api_v1 *azk_linked_neural_backend_v1(void) {
    return NULL;
}

#else

#if defined(AZK_ZENZ_BUNDLED_LLAMA)
#include "llama.h"
#include "ggml-backend.h"
#define AZK_ENTRY azk_neural_backend_v1
#define AZK_REVISION "b4846"
#else
#if defined(__APPLE__)
#include <llama/llama.h>
#include <llama/ggml-backend.h>
#elif defined(_WIN32)
#include "../llama.cpp/include/llama.h"
#include "../llama.cpp/include/ggml-backend.h"
#else
#include "../llama.cpp/llama.h"
#include "../llama.cpp/ggml-backend.h"
#endif
#define AZK_ENTRY azk_linked_neural_backend_v1
#define AZK_REVISION "linked"
#endif

#include <stdlib.h>
#include <string.h>
#include <stdio.h>
#if defined(_WIN32)
#include <windows.h>
#include <wchar.h>
#else
#include <pthread.h>
#endif

#define AZK_BATCH_SIZE 512

struct azk_context {
    struct llama_context *llama;
    struct llama_batch batch;
#if defined(_WIN32)
    struct llama_model *fallback_model;
#endif
};

#if defined(_WIN32)
// Keep the public function table unchanged; Windows needs the path for a CPU retry.
struct windows_model {
    struct llama_model *llama;
    char *path;
    bool cpu_only;
};

static bool load_backend(const wchar_t *name) {
    HMODULE module = GetModuleHandleW(L"llama.dll");
    wchar_t path[32768];
    DWORD length = module ? GetModuleFileNameW(module, path, 32768) : 0;
    if (!length || length >= 32768) return false;
    wchar_t *separator = wcsrchr(path, L'\\');
    if (!separator || (size_t)(separator - path + 1) + wcslen(name) >= 32768) return false;
    wcscpy(separator + 1, name);
    int size = WideCharToMultiByte(CP_UTF8, 0, path, -1, NULL, 0, NULL, NULL);
    if (!size) return false;
    char *utf8 = malloc(size);
    if (!utf8) return false;
    bool loaded = WideCharToMultiByte(CP_UTF8, 0, path, -1, utf8, size, NULL, NULL) != 0
        && ggml_backend_load(utf8) != NULL;
    free(utf8);
    return loaded;
}

static BOOL CALLBACK initialize_vulkan(PINIT_ONCE once, PVOID param, PVOID *context) {
    (void)once;
    (void)context;
    *(bool *)param = load_backend(L"ggml-vulkan.dll");
    return TRUE;
}

static bool ensure_vulkan(void) {
    static INIT_ONCE initialized = INIT_ONCE_STATIC_INIT;
    static bool loaded;
    InitOnceExecuteOnce(&initialized, initialize_vulkan, &loaded, NULL);
    return loaded;
}

static BOOL CALLBACK initialize(PINIT_ONCE once, PVOID param, PVOID *context) {
    (void)once;
    (void)param;
    (void)context;
    load_backend(L"ggml-cpu.dll");
    llama_backend_init();
    return TRUE;
}

static void initialize_backend(void) {
    static INIT_ONCE initialized = INIT_ONCE_STATIC_INIT;
    InitOnceExecuteOnce(&initialized, initialize, NULL, NULL);
}
#else
static void initialize_backend(void) {
    static pthread_once_t initialized = PTHREAD_ONCE_INIT;
    pthread_once(&initialized, llama_backend_init);
}
#endif

static struct llama_model *load_llama_model(const char *path, bool cpu_only) {
    initialize_backend();
    struct llama_model_params params = llama_model_default_params();
    params.use_mmap = true;
    ggml_backend_dev_t cpu_devices[] = { NULL, NULL };
    if (cpu_only) {
        cpu_devices[0] = ggml_backend_dev_by_type(GGML_BACKEND_DEVICE_TYPE_CPU);
        if (!cpu_devices[0]) {
            return NULL;
        }
        params.devices = cpu_devices;
        params.n_gpu_layers = 0;
        params.split_mode = LLAMA_SPLIT_MODE_NONE;
    }
#if defined(_WIN32)
    ggml_backend_dev_t gpu_devices[] = { NULL, NULL };
    if (!cpu_only) {
        params.n_gpu_layers = 999;
        if (windows_gpu_device && *windows_gpu_device) {
            size_t count = ggml_backend_dev_count();
            bool *is_gpu = calloc(count, sizeof(*is_gpu));
            const char **names = calloc(count, sizeof(*names));
            const char **descriptions = calloc(count, sizeof(*descriptions));
            if (count && (!is_gpu || !names || !descriptions)) {
                fprintf(stderr, "WARNING: Zenzai GPU device selection allocation failed; using all GPUs\n");
            } else {
                for (size_t i = 0; i < count; ++i) {
                    ggml_backend_dev_t device = ggml_backend_dev_get(i);
                    is_gpu[i] = ggml_backend_dev_type(device) == GGML_BACKEND_DEVICE_TYPE_GPU;
                    names[i] = ggml_backend_dev_name(device);
                    descriptions[i] = ggml_backend_dev_description(device);
                }
                ptrdiff_t index = azk_windows_select_gpu_device_index(count, is_gpu, names, descriptions, windows_gpu_device);
                if (index >= 0) {
                    gpu_devices[0] = ggml_backend_dev_get((size_t)index);
                    params.devices = gpu_devices;
                    params.split_mode = LLAMA_SPLIT_MODE_NONE;
                    fprintf(stderr, "Zenzai GPU device: %s (%s), selector: %s\n",
                            names[index], descriptions[index], windows_gpu_device);
                } else {
                    fprintf(stderr, "WARNING: Zenzai GPU device '%s' did not match any GPU; using all GPUs\n",
                            windows_gpu_device);
                }
            }
            free(is_gpu);
            free(names);
            free(descriptions);
        }
    }
#endif
    struct llama_model *model = llama_model_load_from_file(path, params);
    if (!model) {
        return NULL;
    }
    if (!llama_model_get_vocab(model)) {
        llama_model_free(model);
        return NULL;
    }
    return model;
}

static azk_model *load_model(const char *path, bool cpu_only) {
#if defined(_WIN32)
    initialize_backend();
    if (!cpu_only && !ensure_vulkan()) cpu_only = true;
    struct llama_model *llama = load_llama_model(path, cpu_only);
    if (!llama && !cpu_only) {
        cpu_only = true;
        llama = load_llama_model(path, true);
    }
    if (!llama) return NULL;
    struct windows_model *model = calloc(1, sizeof(*model));
    char *copy = malloc(strlen(path) + 1);
    if (!model || !copy) {
        free(model);
        free(copy);
        llama_model_free(llama);
        return NULL;
    }
    strcpy(copy, path);
    model->llama = llama;
    model->path = copy;
    model->cpu_only = cpu_only;
    return (azk_model *)model;
#else
    return (azk_model *)load_llama_model(path, cpu_only);
#endif
}

static struct llama_model *model_handle(const azk_model *model) {
#if defined(_WIN32)
    return ((const struct windows_model *)model)->llama;
#else
    return (struct llama_model *)model;
#endif
}

static void free_model(azk_model *model) {
    llama_model_free(model_handle(model));
#if defined(_WIN32)
    free(((struct windows_model *)model)->path);
    free(model);
#endif
}

static const struct llama_vocab *vocab(const azk_model *model) {
    return llama_model_get_vocab(model_handle(model));
}

static int32_t vocab_size(const azk_model *model) {
    return llama_vocab_n_tokens(vocab(model));
}

static int32_t bos(const azk_model *model) {
    return llama_vocab_bos(vocab(model));
}

static int32_t eos(const azk_model *model) {
    return llama_vocab_eos(vocab(model));
}

static int32_t tokenize(const azk_model *model, const char *text, int32_t length, int32_t *tokens, int32_t capacity, bool add_bos) {
    return llama_tokenize(vocab(model), text, length, tokens, capacity, add_bos, false);
}

static int32_t token_piece(const azk_model *model, int32_t token, char *buffer, int32_t capacity) {
    return llama_token_to_piece(vocab(model), token, buffer, capacity, 0, false);
}

static azk_context *create_context(azk_model *model, int32_t threads, bool recurrent_history, bool cpu_only) {
#if defined(_WIN32)
    const struct windows_model *windows = (const struct windows_model *)model;
    cpu_only = cpu_only || windows->cpu_only;
    struct llama_model *fallback_model = NULL;
#endif
    struct llama_context_params params = llama_context_default_params();
    params.n_ctx = 512;
    params.n_batch = AZK_BATCH_SIZE;
    params.n_threads = threads;
    params.n_threads_batch = threads;
    params.no_perf = true;
    params.offload_kqv = !cpu_only;
    if (recurrent_history) {
        return NULL;
    }
    params.flash_attn = true;
    params.n_ubatch = 64;
    struct llama_context *llama = llama_init_from_model(model_handle(model), params);
#if defined(_WIN32)
    if (!llama && !cpu_only) {
        fallback_model = load_llama_model(windows->path, true);
        if (fallback_model) {
            params.offload_kqv = false;
            llama = llama_init_from_model(fallback_model, params);
        }
    }
#endif
    if (!llama) {
#if defined(_WIN32)
        if (fallback_model) llama_model_free(fallback_model);
#endif
        return NULL;
    }
    azk_context *context = malloc(sizeof(*context));
    if (!context) {
        llama_free(llama);
#if defined(_WIN32)
        if (fallback_model) llama_model_free(fallback_model);
#endif
        return NULL;
    }
    context->llama = llama;
#if defined(_WIN32)
    context->fallback_model = fallback_model;
#endif
    context->batch = llama_batch_init(AZK_BATCH_SIZE, 0, 1);
    return context;
}

static void free_context(azk_context *context) {
    llama_batch_free(context->batch);
    llama_free(context->llama);
#if defined(_WIN32)
    if (context->fallback_model) llama_model_free(context->fallback_model);
#endif
    free(context);
}

static int32_t decode(azk_context *context, const int32_t *tokens, int32_t count, int32_t position, int32_t sequence, int32_t logits_start) {
    if (count <= 0 || count > AZK_BATCH_SIZE) {
        return -1;
    }
    struct llama_batch *batch = &context->batch;
    batch->n_tokens = count;
    for (int32_t i = 0; i < count; ++i) {
        batch->token[i] = tokens[i];
        batch->pos[i] = position + i;
        batch->n_seq_id[i] = 1;
        batch->seq_id[i][0] = sequence;
        batch->logits[i] = i >= logits_start;
    }
    return llama_decode(context->llama, *batch);
}

static float *logits(azk_context *context) {
    return llama_get_logits(context->llama);
}

static bool remove_sequence(azk_context *context, int32_t sequence, int32_t start, int32_t end) {
    return llama_kv_cache_seq_rm(context->llama, sequence, start, end);
}

static void copy_sequence(azk_context *context, int32_t source, int32_t target, int32_t start, int32_t end) {
    llama_kv_cache_seq_cp(context->llama, source, target, start, end);
}

static int32_t sequence_position(azk_context *context, int32_t sequence) {
    return llama_kv_cache_seq_pos_max(context->llama, sequence);
}

static size_t state_size(azk_context *context, int32_t sequence) {
    return llama_state_seq_get_size(context->llama, sequence);
}

static size_t read_state(azk_context *context, uint8_t *buffer, size_t size, int32_t sequence) {
    return llama_state_seq_get_data(context->llama, buffer, size, sequence);
}

static size_t write_state(azk_context *context, const uint8_t *buffer, size_t size, int32_t sequence) {
    size_t written = llama_state_seq_set_data(context->llama, buffer, size, sequence);
    llama_synchronize(context->llama);
    return written;
}

const azk_neural_api_v1 *AZK_ENTRY(void) {
    static const azk_neural_api_v1 api = {
        .size = sizeof(azk_neural_api_v1),
        .revision = AZK_REVISION,
        .load_model = load_model,
        .free_model = free_model,
        .vocab_size = vocab_size,
        .bos = bos,
        .eos = eos,
        .tokenize = tokenize,
        .token_piece = token_piece,
        .create_context = create_context,
        .free_context = free_context,
        .decode = decode,
        .logits = logits,
        .remove_sequence = remove_sequence,
        .copy_sequence = copy_sequence,
        .sequence_position = sequence_position,
        .state_size = state_size,
        .read_state = read_state,
        .write_state = write_state,
    };
    return &api;
}

#endif
