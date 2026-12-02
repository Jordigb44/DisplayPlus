#include "include/DisplayShim.h"
#include <dlfcn.h>
#include <string.h>

typedef struct IOAVService *IOAVServiceRef;

static void *iokitHandle = NULL;
static void *displayServicesHandle = NULL;
static void *coreDisplayHandle = NULL;

typedef IOAVServiceRef (*AVCreateFn)(CFAllocatorRef, io_service_t);
typedef IOReturn (*AVReadFn)(IOAVServiceRef, uint32_t, uint32_t, void *, uint32_t);
typedef IOReturn (*AVWriteFn)(IOAVServiceRef, uint32_t, uint32_t, void *, uint32_t);
typedef io_service_t (*DisplayPortFn)(CGDirectDisplayID);
typedef int (*DSGetFloatFn)(CGDirectDisplayID, float *);
typedef int (*DSSetFloatFn)(CGDirectDisplayID, float);
typedef bool (*DSCanChangeFn)(CGDirectDisplayID);
typedef CFDictionaryRef (*CoreDisplayInfoFn)(CGDirectDisplayID);

static AVCreateFn avCreate = NULL;
static AVReadFn avRead = NULL;
static AVWriteFn avWrite = NULL;
static DisplayPortFn displayPortFn = NULL;
static DSGetFloatFn dsGetBrightness = NULL;
static DSSetFloatFn dsSetBrightness = NULL;
static DSGetFloatFn dsGetLinearBrightness = NULL;
static DSSetFloatFn dsSetLinearBrightness = NULL;
static DSCanChangeFn dsCanChangeBrightness = NULL;
static DSCanChangeFn dsHasAmbientLightCompensation = NULL;
static CoreDisplayInfoFn coreDisplayInfo = NULL;

static void loadIOKit(void) {
    if (iokitHandle == NULL) {
        iokitHandle = dlopen("/System/Library/Frameworks/IOKit.framework/IOKit", RTLD_LAZY | RTLD_LOCAL);
    }
    if (avCreate == NULL) avCreate = (AVCreateFn)dlsym(RTLD_DEFAULT, "IOAVServiceCreateWithService");
    if (avRead == NULL) avRead = (AVReadFn)dlsym(RTLD_DEFAULT, "IOAVServiceReadI2C");
    if (avWrite == NULL) avWrite = (AVWriteFn)dlsym(RTLD_DEFAULT, "IOAVServiceWriteI2C");
    if (displayPortFn == NULL) displayPortFn = (DisplayPortFn)dlsym(RTLD_DEFAULT, "CGDisplayIOServicePort");
    if (displayPortFn == NULL && iokitHandle) {
        displayPortFn = (DisplayPortFn)dlsym(iokitHandle, "CGDisplayIOServicePort");
    }
}

static void loadDisplayServices(void) {
    if (displayServicesHandle == NULL) {
        displayServicesHandle = dlopen(
            "/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices",
            RTLD_LAZY | RTLD_LOCAL);
    }
    if (displayServicesHandle == NULL) return;
    if (dsGetBrightness == NULL) dsGetBrightness = (DSGetFloatFn)dlsym(displayServicesHandle, "DisplayServicesGetBrightness");
    if (dsSetBrightness == NULL) dsSetBrightness = (DSSetFloatFn)dlsym(displayServicesHandle, "DisplayServicesSetBrightness");
    if (dsGetLinearBrightness == NULL) dsGetLinearBrightness = (DSGetFloatFn)dlsym(displayServicesHandle, "DisplayServicesGetLinearBrightness");
    if (dsSetLinearBrightness == NULL) dsSetLinearBrightness = (DSSetFloatFn)dlsym(displayServicesHandle, "DisplayServicesSetLinearBrightness");
    if (dsCanChangeBrightness == NULL) dsCanChangeBrightness = (DSCanChangeFn)dlsym(displayServicesHandle, "DisplayServicesCanChangeBrightness");
    if (dsHasAmbientLightCompensation == NULL) dsHasAmbientLightCompensation = (DSCanChangeFn)dlsym(displayServicesHandle, "DisplayServicesHasAmbientLightCompensation");
}

static void loadCoreDisplay(void) {
    if (coreDisplayHandle == NULL) {
        coreDisplayHandle = dlopen("/System/Library/Frameworks/CoreDisplay.framework/CoreDisplay", RTLD_LAZY | RTLD_LOCAL);
    }
    if (coreDisplayHandle == NULL) return;
    if (coreDisplayInfo == NULL) {
        coreDisplayInfo = (CoreDisplayInfoFn)dlsym(coreDisplayHandle, "CoreDisplay_DisplayCreateInfoDictionary");
    }
}

io_service_t DPDisplayIOServicePort(CGDirectDisplayID displayID) {
    loadIOKit();
    if (displayPortFn == NULL) return 0;
    return displayPortFn(displayID);
}

static io_service_t copyAVServiceInSubtree(io_service_t entry, int depth) {
    if (entry == 0 || depth > 8) return 0;
    if (IOObjectConformsTo(entry, "DCPAVServiceProxy")) {
        IOObjectRetain(entry);
        return entry;
    }
    io_iterator_t iterator = 0;
    if (IORegistryEntryGetChildIterator(entry, kIOServicePlane, &iterator) != KERN_SUCCESS) {
        return 0;
    }
    io_service_t child = 0;
    io_service_t found = 0;
    while ((child = IOIteratorNext(iterator)) != 0) {
        found = copyAVServiceInSubtree(child, depth + 1);
        IOObjectRelease(child);
        if (found != 0) break;
    }
    IOObjectRelease(iterator);
    return found;
}

static io_service_t copyAVServiceForPort(io_service_t port) {
    if (port == 0) return 0;
    io_service_t cursor = port;
    IOObjectRetain(cursor);
    for (int i = 0; i < 10; i++) {
        io_service_t av = copyAVServiceInSubtree(cursor, 0);
        if (av != 0) {
            IOObjectRelease(cursor);
            return av;
        }
        io_service_t parent = 0;
        if (IORegistryEntryGetParentEntry(cursor, kIOServicePlane, &parent) != KERN_SUCCESS) {
            break;
        }
        IOObjectRelease(cursor);
        cursor = parent;
        if (cursor == 0) break;
    }
    if (cursor != 0) IOObjectRelease(cursor);
    return 0;
}

DPAVServiceRef DPAVServiceCreateForDisplay(CGDirectDisplayID displayID) {
    loadIOKit();
    if (avCreate == NULL) return NULL;
    io_service_t port = DPDisplayIOServicePort(displayID);
    if (port == 0) return NULL;
    io_service_t av = copyAVServiceForPort(port);
    IOObjectRelease(port);
    if (av == 0) return NULL;
    DPAVServiceRef service = (DPAVServiceRef)avCreate(kCFAllocatorDefault, av);
    IOObjectRelease(av);
    return service;
}

DPAVServiceRef DPAVServiceCreateForServiceID(uint64_t entryID) {
    loadIOKit();
    if (avCreate == NULL) return NULL;
    CFMutableDictionaryRef match = IORegistryEntryIDMatching(entryID);
    if (match == NULL) return NULL;
    io_service_t entry = IOServiceGetMatchingService(kIOMainPortDefault, match);
    if (entry == 0) return NULL;
    DPAVServiceRef service = (DPAVServiceRef)avCreate(kCFAllocatorDefault, entry);
    IOObjectRelease(entry);
    return service;
}

void DPAVServiceRelease(DPAVServiceRef service) {
    if (service != NULL) CFRelease((CFTypeRef)service);
}

int DPAVServiceReadI2C(DPAVServiceRef service, uint32_t chipAddress, uint32_t offset,
                       void *buffer, uint32_t length) {
    loadIOKit();
    if (avRead == NULL || service == NULL) return -1;
    return (int)avRead((IOAVServiceRef)service, chipAddress, offset, buffer, length);
}

int DPAVServiceWriteI2C(DPAVServiceRef service, uint32_t chipAddress, uint32_t offset,
                        const void *buffer, uint32_t length) {
    loadIOKit();
    if (avWrite == NULL || service == NULL) return -1;
    return (int)avWrite((IOAVServiceRef)service, chipAddress, offset, (void *)buffer, length);
}

static void addStringProperty(CFMutableDictionaryRef dict, const char *key,
                              io_registry_entry_t entry, CFStringRef property, bool recursive) {
    CFTypeRef value = IORegistryEntryCreateCFProperty(
        entry, property, kCFAllocatorDefault,
        recursive ? (IOOptionBits)kIORegistryIterateRecursively : 0);
    if (value != NULL) {
        if (CFGetTypeID(value) == CFStringGetTypeID()) {
            CFStringRef dictKey = CFStringCreateWithCString(kCFAllocatorDefault, key, kCFStringEncodingUTF8);
            CFDictionarySetValue(dict, dictKey, value);
            CFRelease(dictKey);
        }
        CFRelease(value);
    }
}

CFArrayRef DPCopyDDCServices(void) {
    CFMutableArrayRef result = CFArrayCreateMutable(kCFAllocatorDefault, 0, &kCFTypeArrayCallBacks);
    io_iterator_t iterator = 0;
    if (IOServiceGetMatchingServices(kIOMainPortDefault,
                                     IOServiceMatching("DCPAVServiceProxy"),
                                     &iterator) != KERN_SUCCESS) {
        return result;
    }

    io_service_t entry = 0;
    while ((entry = IOIteratorNext(iterator)) != 0) {
        uint64_t entryID = 0;
        IORegistryEntryGetRegistryEntryID(entry, &entryID);

        CFMutableDictionaryRef info = CFDictionaryCreateMutable(
            kCFAllocatorDefault, 0, &kCFTypeDictionaryKeyCallBacks, &kCFTypeDictionaryValueCallBacks);

        CFNumberRef idNumber = CFNumberCreate(kCFAllocatorDefault, kCFNumberSInt64Type, &entryID);
        CFDictionarySetValue(info, CFSTR("id"), idNumber);
        CFRelease(idNumber);

        io_name_t name = {0};
        IORegistryEntryGetName(entry, name);
        CFStringRef nameString = CFStringCreateWithCString(kCFAllocatorDefault, name, kCFStringEncodingUTF8);
        CFDictionarySetValue(info, CFSTR("name"), nameString);
        CFRelease(nameString);

        io_string_t path = {0};
        if (IORegistryEntryGetPath(entry, kIOServicePlane, path) == KERN_SUCCESS) {
            CFStringRef pathString = CFStringCreateWithCString(kCFAllocatorDefault, path, kCFStringEncodingUTF8);
            if (pathString != NULL) {
                CFDictionarySetValue(info, CFSTR("path"), pathString);
                CFRelease(pathString);
            }
        }

        addStringProperty(info, "location", entry, CFSTR("Location"), true);
        addStringProperty(info, "edid", entry, CFSTR("EDID UUID"), true);

        CFTypeRef attributes = IORegistryEntryCreateCFProperty(
            entry, CFSTR("DisplayAttributes"), kCFAllocatorDefault,
            (IOOptionBits)kIORegistryIterateRecursively);
        if (attributes != NULL && CFGetTypeID(attributes) == CFDictionaryGetTypeID()) {
            CFTypeRef product = CFDictionaryGetValue((CFDictionaryRef)attributes, CFSTR("ProductAttributes"));
            if (product != NULL && CFGetTypeID(product) == CFDictionaryGetTypeID()) {
                CFTypeRef productName = CFDictionaryGetValue((CFDictionaryRef)product, CFSTR("ProductName"));
                if (productName != NULL && CFGetTypeID(productName) == CFStringGetTypeID()) {
                    CFDictionarySetValue(info, CFSTR("productName"), productName);
                }
                CFTypeRef manufacturer = CFDictionaryGetValue((CFDictionaryRef)product, CFSTR("ManufacturerID"));
                if (manufacturer != NULL && CFGetTypeID(manufacturer) == CFStringGetTypeID()) {
                    CFDictionarySetValue(info, CFSTR("manufacturer"), manufacturer);
                }
                CFTypeRef serial = CFDictionaryGetValue((CFDictionaryRef)product, CFSTR("AlphanumericSerialNumber"));
                if (serial != NULL && CFGetTypeID(serial) == CFStringGetTypeID()) {
                    CFDictionarySetValue(info, CFSTR("serial"), serial);
                }
                CFTypeRef numericSerial = CFDictionaryGetValue((CFDictionaryRef)product, CFSTR("SerialNumber"));
                if (numericSerial != NULL && CFGetTypeID(numericSerial) == CFNumberGetTypeID()) {
                    CFDictionarySetValue(info, CFSTR("serialNumber"), numericSerial);
                }
            }
        }
        if (attributes != NULL) CFRelease(attributes);

        CFArrayAppendValue(result, info);
        CFRelease(info);
        IOObjectRelease(entry);
    }
    IOObjectRelease(iterator);
    return result;
}

bool DPDisplayServicesGetBrightness(CGDirectDisplayID displayID, float *value) {
    loadDisplayServices();
    if (dsGetBrightness == NULL || value == NULL) return false;
    return dsGetBrightness(displayID, value) == 0;
}

bool DPDisplayServicesSetBrightness(CGDirectDisplayID displayID, float value) {
    loadDisplayServices();
    if (dsSetBrightness == NULL) return false;
    if (value < 0.0f) value = 0.0f;
    if (value > 1.0f) value = 1.0f;
    return dsSetBrightness(displayID, value) == 0;
}

bool DPDisplayServicesCanChangeBrightness(CGDirectDisplayID displayID) {
    loadDisplayServices();
    if (dsCanChangeBrightness == NULL) return false;
    return dsCanChangeBrightness(displayID);
}

bool DPDisplayServicesGetLinearBrightness(CGDirectDisplayID displayID, float *value) {
    loadDisplayServices();
    if (dsGetLinearBrightness == NULL || value == NULL) return false;
    return dsGetLinearBrightness(displayID, value) == 0;
}

bool DPDisplayServicesSetLinearBrightness(CGDirectDisplayID displayID, float value) {
    loadDisplayServices();
    if (dsSetLinearBrightness == NULL) return false;
    if (value < 0.0f) value = 0.0f;
    if (value > 1.0f) value = 1.0f;
    return dsSetLinearBrightness(displayID, value) == 0;
}

bool DPDisplayServicesHasAmbientLightCompensation(CGDirectDisplayID displayID) {
    loadDisplayServices();
    if (dsHasAmbientLightCompensation == NULL) return false;
    return dsHasAmbientLightCompensation(displayID);
}

CFDictionaryRef DPCopyDisplayInfo(CGDirectDisplayID displayID) {
    loadCoreDisplay();
    if (coreDisplayInfo == NULL) return NULL;
    return coreDisplayInfo(displayID);
}
