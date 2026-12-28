// usage: frida -U -f com.dts.freefireth -l scan.js
// Edit KEYWORD to narrow or widen the classes that get printed.
'use strict';

const KEYWORD = /Player|Weapon|Camera|Damage|Hit|Bullet|Aim|Head|Health|Enemy|Bot|Fire/i;
const MAX_IMAGES = 512;
const MAX_CLASSES_PER_IMAGE = 100000;
const MAX_MEMBERS = 8192;

function findUnityModule() {
    const modules = Process.enumerateModules();
    return modules.find(m => m.name === 'UnityFramework') ||
           modules.find(m => /UnityFramework/i.test(m.name)) || null;
}

const unity = findUnityModule();
if (!unity) {
    console.log('[-] UnityFramework not loaded yet. Start Free Fire, wait for the title screen, then run again.');
} else {
    console.log('[+] UnityFramework @ ' + unity.base);
    run();
}

function run() {
    const cache = {};

    function exp(name) {
        if (name in cache) return cache[name];
        let p = null;
        if (typeof unity.findExportByName === 'function') p = unity.findExportByName(name);
        if (!p && typeof Module.findGlobalExportByName === 'function') p = Module.findGlobalExportByName(name);
        if (!p && typeof Module.findExportByName === 'function') {
            p = Module.findExportByName(unity.name, name) || Module.findExportByName(null, name);
        }
        cache[name] = p;
        return p;
    }

    function fn(name, ret, args, required) {
        const p = exp(name);
        if (!p) {
            if (required) console.log('[-] missing export ' + name);
            return null;
        }
        return new NativeFunction(p, ret, args);
    }

    const api = {
        domainGet: fn('il2cpp_domain_get', 'pointer', [], true),
        domainGetAssemblies: fn('il2cpp_domain_get_assemblies', 'pointer', ['pointer', 'pointer'], true),
        assemblyGetImage: fn('il2cpp_assembly_get_image', 'pointer', ['pointer'], false),
        imageGetName: fn('il2cpp_image_get_name', 'pointer', ['pointer'], false),
        imageGetFilename: fn('il2cpp_image_get_filename', 'pointer', ['pointer'], false),
        imageClassCount: fn('il2cpp_image_get_class_count', 'size_t', ['pointer'], true),
        imageGetClass: fn('il2cpp_image_get_class', 'pointer', ['pointer', 'size_t'], true),
        classGetName: fn('il2cpp_class_get_name', 'pointer', ['pointer'], true),
        classGetNamespace: fn('il2cpp_class_get_namespace', 'pointer', ['pointer'], false),
        classGetParent: fn('il2cpp_class_get_parent', 'pointer', ['pointer'], false),
        classGetMethods: fn('il2cpp_class_get_methods', 'pointer', ['pointer', 'pointer'], true),
        methodGetName: fn('il2cpp_method_get_name', 'pointer', ['pointer'], true),
        methodGetParamCount: fn('il2cpp_method_get_param_count', 'uint', ['pointer'], true),
        classGetFields: fn('il2cpp_class_get_fields', 'pointer', ['pointer', 'pointer'], false),
        fieldGetName: fn('il2cpp_field_get_name', 'pointer', ['pointer'], false),
        fieldGetOffset: fn('il2cpp_field_get_offset', 'size_t', ['pointer'], false),
    };

    const required = [
        api.domainGet, api.domainGetAssemblies, api.imageClassCount, api.imageGetClass,
        api.classGetName, api.classGetMethods, api.methodGetName, api.methodGetParamCount,
    ];
    if (required.some(f => !f)) {
        console.log('[-] required il2cpp exports missing; this build hides them or uses a different runtime.');
        return;
    }

    function cstr(p) {
        if (!p || p.isNull()) return '';
        try { return p.readCString() || ''; } catch (e) { return ''; }
    }

    const domain = api.domainGet();
    if (domain.isNull()) {
        console.log('[-] il2cpp_domain_get returned null');
        return;
    }

    const sizePtr = Memory.alloc(8);
    sizePtr.writeU64(0);
    const assemblies = api.domainGetAssemblies(domain, sizePtr);
    const assemblyCount = sizePtr.readU64().toNumber();
    console.log('[+] assemblies: ' + assemblyCount);
    if (assemblies.isNull() || assemblyCount === 0) {
        console.log('[-] no assemblies');
        return;
    }

    let matches = 0;
    const imageLimit = Math.min(assemblyCount, MAX_IMAGES);

    for (let i = 0; i < imageLimit; i++) {
        const asm = assemblies.add(i * Process.pointerSize).readPointer();
        let image = null;
        if (api.assemblyGetImage) image = api.assemblyGetImage(asm);
        if (!image || image.isNull()) image = asm.readPointer(); // Il2CppAssembly starts with Il2CppImage*
        if (!image || image.isNull()) continue;

        let imageName = '';
        if (api.imageGetName) imageName = cstr(api.imageGetName(image));
        if (!imageName && api.imageGetFilename) imageName = cstr(api.imageGetFilename(image));

        const classCount = Math.min(api.imageClassCount(image).toNumber(), MAX_CLASSES_PER_IMAGE);
        for (let c = 0; c < classCount; c++) {
            const klass = api.imageGetClass(image, c);
            if (klass.isNull()) continue;

            const ns = api.classGetNamespace ? cstr(api.classGetNamespace(klass)) : '';
            const name = cstr(api.classGetName(klass));
            const full = ns ? ns + '.' + name : name;
            if (!KEYWORD.test(full)) continue;

            matches++;
            let parent = '';
            if (api.classGetParent) {
                const parentPtr = api.classGetParent(klass);
                if (parentPtr && !parentPtr.isNull()) parent = ' : ' + cstr(api.classGetName(parentPtr));
            }
            console.log('\n[' + imageName + '] class ' + full + parent + '  (' + klass + ')');

            if (api.classGetFields) {
                const it = Memory.alloc(Process.pointerSize);
                it.writePointer(ptr(0));
                for (let n = 0; n < MAX_MEMBERS; n++) {
                    const field = api.classGetFields(klass, it);
                    if (field.isNull()) break;
                    console.log('    field ' + cstr(api.fieldGetName(field)) +
                                '  offset=0x' + api.fieldGetOffset(field).toString(16));
                }
            }

            const it = Memory.alloc(Process.pointerSize);
            it.writePointer(ptr(0));
            for (let n = 0; n < MAX_MEMBERS; n++) {
                const method = api.classGetMethods(klass, it);
                if (method.isNull()) break;
                // First pointer of Il2CppMethodInfo is methodPointer in common Unity layouts.
                let entry = '?';
                try { entry = method.readPointer().toString(); } catch (e) {}
                console.log('    method ' + cstr(api.methodGetName(method)) +
                            '(' + api.methodGetParamCount(method) + ')' +
                            '  mi=' + method + '  fn=' + entry);
            }
        }
    }

    console.log('\n[+] matched classes: ' + matches);
}
