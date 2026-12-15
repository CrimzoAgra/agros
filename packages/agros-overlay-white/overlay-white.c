/*
 * VK_LAYER_AGROS_overlay_white: Steam's overlay as bright as the desktop in an HDR game.
 *
 * In an HDR game Steam's overlay layer draws its own picture in HDR with its white at 203 nits, a number fixed in the
 * layer (no setting, no variable; Steam's "SDR content brightness" is gamescope's alone). The desktop's white on an
 * HDR screen is what Settings' brightness says (250 nits, 600 on a bright one), so the overlay looked greyed out.
 * Steam's layer hands that number to its shader in one push constant: 16 bytes for the fragment stage, {203.0, 0, 0,
 * 0}. This layer, below Steam's, puts the nits of AGROS_OVERLAY_WHITE in its place and changes nothing else.
 *
 * game-hdr turns it on by name (VK_INSTANCE_LAYERS), which is what puts it below every implicit layer, Steam's too:
 * a layer named by the environment comes after them, as GE-Proton's VK_LAYER_GE_hdr_colorspace does, named by Wine.
 * Every name it doesn't know goes on to the layer below (GE-Proton's vkSetNextSwapchainHostColorSpaceGE among them).
 *
 * shortcut: Steam's push constant known by its bytes, a later Steam that sends it otherwise gets its 203 back (the
 * overlay grey again, nothing broken): read its layer's vkCmdPushConstants call again then.
 */
#include <pthread.h>
#include <stdatomic.h>
#include <stdlib.h>
#include <string.h>

#include <vulkan/vulkan.h>
#include <vulkan/vk_layer.h>

#define EXPORT __attribute__((visibility("default")))

/* An instance or a device this layer is in. Never freed, reused once its key is NULL (destroyed): a reader walks the
 * list without the lock, once per push constant */
struct chain {
    struct chain *next;
    _Atomic(void *) key;             /* its dispatch table: each of its handles starts with it */
    PFN_vkGetInstanceProcAddr gipa;  /* (an instance's) */
    PFN_vkGetDeviceProcAddr gdpa;    /* (a device's, as the two below) */
    PFN_vkCmdPushConstants push;
    PFN_vkVoidFunction destroy;
};

static pthread_mutex_t lock = PTHREAD_MUTEX_INITIALIZER;
static _Atomic(struct chain *) chains;
static _Atomic(struct chain *) last_device;
static float white;  /* AGROS_OVERLAY_WHITE's nits; 0: nothing changed */

static void *key_of(const void *handle) { return *(void *const *)handle; }

static struct chain *find(const void *handle)
{
    void *key = key_of(handle);
    for (struct chain *c = atomic_load(&chains); c; c = c->next)
        if (atomic_load(&c->key) == key) return c;
    return NULL;
}

static struct chain *add(void *key, struct chain fresh)
{
    struct chain *c;
    pthread_mutex_lock(&lock);
    for (c = atomic_load(&chains); c && atomic_load(&c->key); c = c->next);
    int reused = c != NULL;
    if (!c) c = calloc(1, sizeof(*c));
    if (c) {
        /* (the key last: a reader that finds it finds the rest set) */
        c->gipa = fresh.gipa, c->gdpa = fresh.gdpa, c->push = fresh.push, c->destroy = fresh.destroy;
        atomic_store(&c->key, key);
        if (!reused) {
            c->next = atomic_load(&chains);
            atomic_store(&chains, c);
        }
    }
    pthread_mutex_unlock(&lock);
    return c;
}

/* Steam's overlay's white level as it goes to its shader (see the top): out gets it with AgrOS's nits, 1 returned.
 * Anything else: 0, out untouched */
EXPORT int agros_overlay_white(uint32_t stages, uint32_t offset, uint32_t size, const void *values, float nits,
                               float out[4])
{
    static const float steam[4] = { 203.0f, 0.0f, 0.0f, 0.0f };
    if (stages != VK_SHADER_STAGE_FRAGMENT_BIT || offset != 0 || size != sizeof(steam) || !values ||
        memcmp(values, steam, sizeof(steam)))
        return 0;
    memcpy(out, steam, sizeof(steam));
    out[0] = nits;
    return 1;
}

static VKAPI_ATTR void VKAPI_CALL layer_CmdPushConstants(VkCommandBuffer cmd, VkPipelineLayout layout,
                                                         VkShaderStageFlags stages, uint32_t offset, uint32_t size,
                                                         const void *values)
{
    struct chain *c = find(cmd);
    float ours[4];
    /* (a layer's own command buffer it never gave the loader's key: the device made last, the same code below) */
    if (!(c && c->push) && !(c = atomic_load(&last_device))) return;
    if (agros_overlay_white(stages, offset, size, values, white, ours)) values = ours;
    c->push(cmd, layout, stages, offset, size, values);
}

static VKAPI_ATTR PFN_vkVoidFunction VKAPI_CALL layer_GetInstanceProcAddr(VkInstance instance, const char *name);
static VKAPI_ATTR PFN_vkVoidFunction VKAPI_CALL layer_GetDeviceProcAddr(VkDevice device, const char *name);

static VKAPI_ATTR VkResult VKAPI_CALL layer_CreateInstance(const VkInstanceCreateInfo *info,
                                                           const VkAllocationCallbacks *allocator, VkInstance *instance)
{
    VkLayerInstanceCreateInfo *link = (VkLayerInstanceCreateInfo *)info->pNext;
    while (link && !(link->sType == VK_STRUCTURE_TYPE_LOADER_INSTANCE_CREATE_INFO && link->function == VK_LAYER_LINK_INFO))
        link = (VkLayerInstanceCreateInfo *)link->pNext;
    if (!link) return VK_ERROR_INITIALIZATION_FAILED;
    PFN_vkGetInstanceProcAddr gipa = link->u.pLayerInfo->pfnNextGetInstanceProcAddr;
    PFN_vkCreateInstance create = (PFN_vkCreateInstance)gipa(VK_NULL_HANDLE, "vkCreateInstance");
    if (!create) return VK_ERROR_INITIALIZATION_FAILED;
    link->u.pLayerInfo = link->u.pLayerInfo->pNext;
    VkResult res = create(info, allocator, instance);
    if (res != VK_SUCCESS) return res;
    struct chain fresh = { .gipa = gipa, .destroy = gipa(*instance, "vkDestroyInstance") };
    if (!add(key_of(*instance), fresh)) {
        if (fresh.destroy) ((PFN_vkDestroyInstance)fresh.destroy)(*instance, allocator);
        return VK_ERROR_OUT_OF_HOST_MEMORY;
    }
    return VK_SUCCESS;
}

static VKAPI_ATTR VkResult VKAPI_CALL layer_CreateDevice(VkPhysicalDevice physical, const VkDeviceCreateInfo *info,
                                                         const VkAllocationCallbacks *allocator, VkDevice *device)
{
    VkLayerDeviceCreateInfo *link = (VkLayerDeviceCreateInfo *)info->pNext;
    while (link && !(link->sType == VK_STRUCTURE_TYPE_LOADER_DEVICE_CREATE_INFO && link->function == VK_LAYER_LINK_INFO))
        link = (VkLayerDeviceCreateInfo *)link->pNext;
    if (!link) return VK_ERROR_INITIALIZATION_FAILED;
    PFN_vkGetInstanceProcAddr gipa = link->u.pLayerInfo->pfnNextGetInstanceProcAddr;
    PFN_vkGetDeviceProcAddr gdpa = link->u.pLayerInfo->pfnNextGetDeviceProcAddr;
    PFN_vkCreateDevice create = (PFN_vkCreateDevice)gipa(VK_NULL_HANDLE, "vkCreateDevice");
    if (!create) return VK_ERROR_INITIALIZATION_FAILED;
    link->u.pLayerInfo = link->u.pLayerInfo->pNext;
    VkResult res = create(physical, info, allocator, device);
    if (res != VK_SUCCESS) return res;
    struct chain fresh = { .gdpa = gdpa, .destroy = gdpa(*device, "vkDestroyDevice"),
                           .push = (PFN_vkCmdPushConstants)gdpa(*device, "vkCmdPushConstants") };
    struct chain *c = fresh.push ? add(key_of(*device), fresh) : NULL;
    if (!c) {
        if (fresh.destroy) ((PFN_vkDestroyDevice)fresh.destroy)(*device, allocator);
        return VK_ERROR_OUT_OF_HOST_MEMORY;
    }
    atomic_store(&last_device, c);
    return VK_SUCCESS;
}

/* (an instance's or a device's: the same call but for the handle's type) */
static VKAPI_ATTR void VKAPI_CALL layer_Destroy(void *handle, const VkAllocationCallbacks *allocator)
{
    struct chain *c = handle ? find(handle) : NULL;
    if (!c) return;
    struct chain *was = c;
    PFN_vkVoidFunction destroy = c->destroy;  /* (read first: its place is another's to take from the next line on) */
    atomic_compare_exchange_strong(&last_device, &was, NULL);
    atomic_store(&c->key, NULL);
    if (destroy) ((void (VKAPI_PTR *)(void *, const VkAllocationCallbacks *))destroy)(handle, allocator);
}

static PFN_vkVoidFunction device_function(const char *name)
{
    if (!strcmp(name, "vkGetDeviceProcAddr")) return (PFN_vkVoidFunction)layer_GetDeviceProcAddr;
    if (!strcmp(name, "vkDestroyDevice")) return (PFN_vkVoidFunction)layer_Destroy;
    if (white && !strcmp(name, "vkCmdPushConstants")) return (PFN_vkVoidFunction)layer_CmdPushConstants;
    return NULL;
}

static VKAPI_ATTR PFN_vkVoidFunction VKAPI_CALL layer_GetDeviceProcAddr(VkDevice device, const char *name)
{
    PFN_vkVoidFunction f = device_function(name);
    struct chain *c;
    if (f) return f;
    return device && (c = find(device)) && c->gdpa ? c->gdpa(device, name) : NULL;
}

static VKAPI_ATTR PFN_vkVoidFunction VKAPI_CALL layer_GetInstanceProcAddr(VkInstance instance, const char *name)
{
    PFN_vkVoidFunction f;
    struct chain *c;
    if (!strcmp(name, "vkGetInstanceProcAddr")) return (PFN_vkVoidFunction)layer_GetInstanceProcAddr;
    if (!strcmp(name, "vkCreateInstance")) return (PFN_vkVoidFunction)layer_CreateInstance;
    if (!strcmp(name, "vkDestroyInstance")) return (PFN_vkVoidFunction)layer_Destroy;
    if (!strcmp(name, "vkCreateDevice")) return (PFN_vkVoidFunction)layer_CreateDevice;
    if ((f = device_function(name))) return f;
    return instance && (c = find(instance)) && c->gipa ? c->gipa(instance, name) : NULL;
}

EXPORT VKAPI_ATTR VkResult VKAPI_CALL vkNegotiateLoaderLayerInterfaceVersion(VkNegotiateLayerInterface *version)
{
    if (!version || version->sType != LAYER_NEGOTIATE_INTERFACE_STRUCT) return VK_ERROR_INITIALIZATION_FAILED;
    if (version->loaderLayerInterfaceVersion > 2) version->loaderLayerInterfaceVersion = 2;
    version->pfnGetInstanceProcAddr = layer_GetInstanceProcAddr;
    version->pfnGetDeviceProcAddr = layer_GetDeviceProcAddr;
    version->pfnGetPhysicalDeviceProcAddr = NULL;
    /* (whole nits, by hand: no strtol, which a new glibc swaps for one an older game runtime doesn't have) */
    const char *v = getenv("AGROS_OVERLAY_WHITE");
    unsigned n = 0;
    for (; v && *v >= '0' && *v <= '9' && n < 100000; v++) n = n * 10 + (unsigned)(*v - '0');
    white = v && !*v && n >= 80 && n <= 10000 ? (float)n : 0.0f;
    return VK_SUCCESS;
}
