#ifndef DISPLAY_SHIM_H
#define DISPLAY_SHIM_H

#include <CoreGraphics/CoreGraphics.h>
#include <CoreFoundation/CoreFoundation.h>
#include <IOKit/IOKitLib.h>
#include <stdint.h>
#include <stdbool.h>

#ifdef __cplusplus
extern "C" {
#endif

typedef void *DPAVServiceRef;

/* IOKit service port for a display (the public API was removed from the SDK,
   but the symbol is still present at runtime on current macOS releases). */
io_service_t DPDisplayIOServicePort(CGDirectDisplayID displayID);

/* Creates an IOAVService for the display by walking the IORegistry. */
DPAVServiceRef DPAVServiceCreateForDisplay(CGDirectDisplayID displayID);

/* Creates an IOAVService for a registry entry ID returned by DPCopyDDCServices. */
DPAVServiceRef DPAVServiceCreateForServiceID(uint64_t entryID);

void DPAVServiceRelease(DPAVServiceRef service);
int DPAVServiceReadI2C(DPAVServiceRef service, uint32_t chipAddress, uint32_t offset,
                       void *buffer, uint32_t length);
int DPAVServiceWriteI2C(DPAVServiceRef service, uint32_t chipAddress, uint32_t offset,
                        const void *buffer, uint32_t length);

/* Array of dictionaries describing the DDC-capable AV services found. */
CFArrayRef DPCopyDDCServices(void);

/* Private DisplayServices.framework helpers (built-in / Apple displays). */
bool DPDisplayServicesGetBrightness(CGDirectDisplayID displayID, float *value);
bool DPDisplayServicesSetBrightness(CGDirectDisplayID displayID, float value);
bool DPDisplayServicesCanChangeBrightness(CGDirectDisplayID displayID);
bool DPDisplayServicesGetLinearBrightness(CGDirectDisplayID displayID, float *value);
bool DPDisplayServicesSetLinearBrightness(CGDirectDisplayID displayID, float value);
bool DPDisplayServicesHasAmbientLightCompensation(CGDirectDisplayID displayID);

/* Private CoreDisplay info dictionary (vendor/product/serial/EDID metadata). */
CFDictionaryRef DPCopyDisplayInfo(CGDirectDisplayID displayID);

#ifdef __cplusplus
}
#endif

#endif
