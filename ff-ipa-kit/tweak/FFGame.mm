#import "FFGame.h"
#import <dlfcn.h>
#import <atomic>
#import <cstdio>
#import <cstring>
#import <string>

struct Il2CppDomain;
struct Il2CppAssembly;
struct Il2CppImage;
struct Il2CppClass;
struct MethodInfo;
struct FieldInfo;

namespace {

std::atomic<bool> gLocationEnabled{false};
std::atomic<bool> gHeadshotEnabled{false};

/* Unity's public il2cpp API, resolved at runtime from UnityFramework. */
struct Api {
    void *handle;
    const Il2CppDomain *(*domain_get)();
    const Il2CppAssembly **(*domain_get_assemblies)(const Il2CppDomain *, size_t *);
    const Il2CppImage *(*assembly_get_image)(const Il2CppAssembly *);
    const char *(*image_get_name)(const Il2CppImage *);
    const char *(*image_get_filename)(const Il2CppImage *);
    size_t (*image_get_class_count)(const Il2CppImage *);
    Il2CppClass *(*image_get_class)(const Il2CppImage *, size_t);
    const char *(*class_get_name)(Il2CppClass *);
    const char *(*class_get_namespace)(Il2CppClass *);
    Il2CppClass *(*class_get_parent)(Il2CppClass *);
    const MethodInfo *(*class_get_methods)(Il2CppClass *, void **);
    const char *(*method_get_name)(const MethodInfo *);
    uint8_t (*method_get_param_count)(const MethodInfo *);
    const FieldInfo *(*class_get_fields)(Il2CppClass *, void **);
    const char *(*field_get_name)(const FieldInfo *);
    size_t (*field_get_offset)(const FieldInfo *);
};

template <typename Fn>
bool bindSymbol(Fn &slot, void *handle, const char *name) {
    void *symbol = dlsym(handle, name);
    if (!symbol) {
        symbol = dlsym(RTLD_DEFAULT, name);
    }
    slot = reinterpret_cast<Fn>(symbol);
    return symbol != nullptr;
}

void *openUnityFramework() {
    NSString *executable = NSBundle.mainBundle.executablePath;
    if (executable.length > 0) {
        NSString *dir = executable.stringByDeletingLastPathComponent;
        NSString *path = [dir stringByAppendingPathComponent:@"Frameworks/UnityFramework.framework/UnityFramework"];
        void *handle = dlopen(path.fileSystemRepresentation, RTLD_NOW | RTLD_GLOBAL);
        if (handle) {
            return handle;
        }
    }
    return dlopen(nullptr, RTLD_NOW);
}

bool resolveApi(Api &api) {
    memset(&api, 0, sizeof(api));
    api.handle = openUnityFramework();
    if (!api.handle) {
        return false;
    }

    bool ok = true;
    ok &= bindSymbol(api.domain_get, api.handle, "il2cpp_domain_get");
    ok &= bindSymbol(api.domain_get_assemblies, api.handle, "il2cpp_domain_get_assemblies");
    ok &= bindSymbol(api.assembly_get_image, api.handle, "il2cpp_assembly_get_image");
    ok &= bindSymbol(api.image_get_class_count, api.handle, "il2cpp_image_get_class_count");
    ok &= bindSymbol(api.image_get_class, api.handle, "il2cpp_image_get_class");
    ok &= bindSymbol(api.class_get_name, api.handle, "il2cpp_class_get_name");
    ok &= bindSymbol(api.class_get_namespace, api.handle, "il2cpp_class_get_namespace");
    ok &= bindSymbol(api.class_get_parent, api.handle, "il2cpp_class_get_parent");
    ok &= bindSymbol(api.class_get_methods, api.handle, "il2cpp_class_get_methods");
    ok &= bindSymbol(api.method_get_name, api.handle, "il2cpp_method_get_name");
    ok &= bindSymbol(api.method_get_param_count, api.handle, "il2cpp_method_get_param_count");
    ok &= bindSymbol(api.class_get_fields, api.handle, "il2cpp_class_get_fields");
    ok &= bindSymbol(api.field_get_name, api.handle, "il2cpp_field_get_name");
    ok &= bindSymbol(api.field_get_offset, api.handle, "il2cpp_field_get_offset");

    /* Optional across Unity versions; either one names the image in the dump. */
    bindSymbol(api.image_get_name, api.handle, "il2cpp_image_get_name");
    bindSymbol(api.image_get_filename, api.handle, "il2cpp_image_get_filename");
    if (!api.image_get_name && !api.image_get_filename) {
        ok = false;
    }
    return ok;
}

constexpr size_t kMaxImages = 1024;
constexpr size_t kMaxClassesPerImage = 200000;
constexpr size_t kMaxMembersPerClass = 16384;
constexpr unsigned long kMaxDumpBytes = 256UL * 1024UL * 1024UL;

void writeClass(FILE *out, Api &api, Il2CppClass *klass) {
    const char *ns = api.class_get_namespace(klass);
    const char *name = api.class_get_name(klass);
    Il2CppClass *parent = api.class_get_parent(klass);
    const char *parentName = parent ? api.class_get_name(parent) : nullptr;
    fprintf(out, "class %s%s%s : %s\n",
            (ns && ns[0]) ? ns : "",
            (ns && ns[0]) ? "." : "",
            name ? name : "?",
            parentName ? parentName : "-");

    void *iter = nullptr;
    for (size_t i = 0; i < kMaxMembersPerClass; i++) {
        const FieldInfo *field = api.class_get_fields(klass, &iter);
        if (!field) {
            break;
        }
        const char *fieldName = api.field_get_name(field);
        fprintf(out, "  field %s offset=0x%zx\n", fieldName ? fieldName : "?", api.field_get_offset(field));
    }

    iter = nullptr;
    for (size_t i = 0; i < kMaxMembersPerClass; i++) {
        const MethodInfo *method = api.class_get_methods(klass, &iter);
        if (!method) {
            break;
        }
        const char *methodName = api.method_get_name(method);
        fprintf(out, "  method %s argc=%u\n",
                methodName ? methodName : "?",
                (unsigned)api.method_get_param_count(method));
    }
}

bool dumpToFile(const char *path, std::string &summary) {
    Api api;
    if (!resolveApi(api)) {
        summary = "il2cpp exports not found (UnityFramework not loaded?)";
        return false;
    }

    FILE *out = fopen(path, "wb");
    if (!out) {
        summary = "cannot open output file";
        return false;
    }
    static char ioBuffer[1 << 20];
    setvbuf(out, ioBuffer, _IOFBF, sizeof(ioBuffer));

    const Il2CppDomain *domain = api.domain_get();
    if (!domain) {
        fclose(out);
        summary = "il2cpp_domain_get returned null";
        return false;
    }

    size_t assemblyCount = 0;
    const Il2CppAssembly **assemblies = api.domain_get_assemblies(domain, &assemblyCount);
    if (!assemblies || assemblyCount == 0) {
        fclose(out);
        summary = "no il2cpp assemblies";
        return false;
    }

    fprintf(out, "# FFHack il2cpp dump, %zu assemblies\n", assemblyCount);
    const size_t imageCount = assemblyCount < kMaxImages ? assemblyCount : kMaxImages;
    size_t totalClasses = 0;
    bool capped = false;

    for (size_t i = 0; i < imageCount && !capped; i++) {
        const Il2CppImage *image = api.assembly_get_image(assemblies[i]);
        if (!image) {
            continue;
        }
        const char *imageName = api.image_get_name ? api.image_get_name(image) : nullptr;
        if (!imageName && api.image_get_filename) {
            imageName = api.image_get_filename(image);
        }
        size_t classCount = api.image_get_class_count(image);
        if (classCount > kMaxClassesPerImage) {
            classCount = kMaxClassesPerImage;
        }
        fprintf(out, "\n# image %s classes=%zu\n", imageName ? imageName : "?", classCount);

        for (size_t c = 0; c < classCount; c++) {
            Il2CppClass *klass = api.image_get_class(image, c);
            if (!klass) {
                continue;
            }
            writeClass(out, api, klass);
            totalClasses++;
            if ((totalClasses & 0x3FF) == 0) {
                fflush(out);
                long pos = ftell(out);
                if (pos < 0 || (unsigned long)pos > kMaxDumpBytes) {
                    capped = true;
                    break;
                }
            }
        }
    }

    if (capped) {
        fprintf(out, "\n# output capped at %lu bytes\n", kMaxDumpBytes);
    }
    fflush(out);
    fclose(out);

    char result[192];
    snprintf(result, sizeof(result), "Dumped %zu classes%s to Documents/ff_il2cpp_dump.txt",
             totalClasses, capped ? " (capped)" : "");
    summary = result;
    return true;
}

}  // namespace

void FFGameSetLocationEnabled(BOOL enabled) {
    gLocationEnabled.store(enabled);
    NSLog(@"[FFHack] location=%d", enabled ? 1 : 0);
}

void FFGameSetHeadshotEnabled(BOOL enabled) {
    gHeadshotEnabled.store(enabled);
    NSLog(@"[FFHack] headshot=%d", enabled ? 1 : 0);
}

BOOL FFGameLocationEnabled(void) {
    return gLocationEnabled.load();
}

BOOL FFGameHeadshotEnabled(void) {
    return gHeadshotEnabled.load();
}

void FFGameDumpIl2Cpp(NSString *path, void (^completion)(BOOL, NSString *)) {
    NSString *target = [path copy];
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        @autoreleasepool {
            std::string summary;
            bool ok = dumpToFile(target.fileSystemRepresentation, summary);
            NSString *message = [NSString stringWithUTF8String:summary.c_str()] ?: @"dump failed";
            NSLog(@"[FFHack] %@", message);
            if (completion) {
                completion(ok, message);
            }
        }
    });
}
