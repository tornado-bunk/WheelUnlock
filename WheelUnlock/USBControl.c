#include "USBControl.h"

#include <CoreFoundation/CoreFoundation.h>
#include <IOKit/IOCFPlugIn.h>
#include <IOKit/usb/IOUSBLib.h>
#include <string.h>

int32_t wu_send_hid_output_report(io_service_t service, const uint8_t *data, uint16_t length) {
    if (!service || !data || length == 0 || length > 64) {
        return kIOReturnBadArgument;
    }

    IOCFPlugInInterface **plugIn = NULL;
    SInt32 score = 0;
    kern_return_t kr = IOCreatePlugInInterfaceForService(
        service,
        kIOUSBDeviceUserClientTypeID,
        kIOCFPlugInInterfaceID,
        &plugIn,
        &score
    );
    if (kr != KERN_SUCCESS || !plugIn) {
        return kr != KERN_SUCCESS ? kr : kIOReturnError;
    }

    IOUSBDeviceInterface **dev = NULL;
    HRESULT hr = (*plugIn)->QueryInterface(
        plugIn,
        CFUUIDGetUUIDBytes(kIOUSBDeviceInterfaceID),
        (LPVOID *)&dev
    );
    (*plugIn)->Release(plugIn);

    if (hr != 0 || !dev) {
        return kIOReturnNoDevice;
    }

    uint8_t buf[64];
    memcpy(buf, data, length);

    IOUSBDevRequest req;
    memset(&req, 0, sizeof(req));
    req.bmRequestType = USBmakebmRequestType(kUSBOut, kUSBClass, kUSBInterface); // 0x21
    req.bRequest = 0x09;   // HID SET_REPORT
    req.wValue = 0x0200;   // Output Report, Report ID 0
    req.wIndex = 0;        // Interface 0
    req.wLength = length;
    req.pData = buf;

    kr = (*dev)->DeviceRequest(dev, &req);
    (*dev)->Release(dev);
    return kr;
}

int32_t wu_send_hid_output_report_vid_pid(uint16_t vid, uint16_t pid, const uint8_t *data, uint16_t length) {
    CFMutableDictionaryRef matching = IOServiceMatching("IOUSBHostDevice");
    if (!matching) {
        return kIOReturnNoMemory;
    }

    CFMutableDictionaryRef props = CFDictionaryCreateMutable(
        kCFAllocatorDefault, 0,
        &kCFTypeDictionaryKeyCallBacks,
        &kCFTypeDictionaryValueCallBacks
    );
    if (!props) {
        CFRelease(matching);
        return kIOReturnNoMemory;
    }

    int32_t vidVal = vid;
    int32_t pidVal = pid;
    CFNumberRef vidRef = CFNumberCreate(kCFAllocatorDefault, kCFNumberSInt32Type, &vidVal);
    CFNumberRef pidRef = CFNumberCreate(kCFAllocatorDefault, kCFNumberSInt32Type, &pidVal);
    CFDictionarySetValue(props, CFSTR(kUSBVendorID), vidRef);
    CFDictionarySetValue(props, CFSTR(kUSBProductID), pidRef);
    CFRelease(vidRef);
    CFRelease(pidRef);

    CFDictionarySetValue(matching, CFSTR(kIOPropertyMatchKey), props);
    CFRelease(props);

    io_service_t service = IOServiceGetMatchingService(kIOMainPortDefault, matching);
    if (!service) {
        return kIOReturnNotFound;
    }

    int32_t result = wu_send_hid_output_report(service, data, length);
    IOObjectRelease(service);
    return result;
}
