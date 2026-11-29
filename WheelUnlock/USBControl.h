#ifndef USBControl_h
#define USBControl_h

#include <IOKit/IOKitLib.h>
#include <stdint.h>

/// Sends a raw HID Class SET_REPORT (Output, Report ID 0) over USB Control Endpoint 0.
/// Bypasses IOHIDManager / IOUserUSBHostHIDDevice so it succeeds even during the macOS
/// G27 0xC294 disconnect loop. Returns 0 (KERN_SUCCESS) on success, or an IOReturn error code.
int32_t wu_send_hid_output_report(io_service_t service, const uint8_t *data, uint16_t length);

/// Finds the first matching USB device by VID/PID and sends a HID Output Report over Endpoint 0.
int32_t wu_send_hid_output_report_vid_pid(uint16_t vid, uint16_t pid, const uint8_t *data, uint16_t length);

#endif /* USBControl_h */
