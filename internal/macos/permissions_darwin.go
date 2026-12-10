//go:build darwin

package macos

/*
#cgo CFLAGS: -x objective-c -fobjc-arc -mmacosx-version-min=11.0
#cgo LDFLAGS: -framework AVFoundation

#import <AVFoundation/AVFoundation.h>

static long micStatus(void) {
	@autoreleasepool {
		return [AVCaptureDevice authorizationStatusForMediaType:AVMediaTypeAudio];
	}
}

static bool requestMic(void) {
	@autoreleasepool {
		dispatch_semaphore_t answered = dispatch_semaphore_create(0);
		__block BOOL granted = NO;
		[AVCaptureDevice requestAccessForMediaType:AVMediaTypeAudio completionHandler:^(BOOL ok) {
			granted = ok;
			dispatch_semaphore_signal(answered);
		}];
		dispatch_semaphore_wait(answered, DISPATCH_TIME_FOREVER);
		return granted;
	}
}
*/
import "C"

import (
	"fmt"
	"os/exec"
)

// MicrophoneStatus is "authorized", "denied", "restricted" or "notDetermined".
func MicrophoneStatus() string {
	switch C.micStatus() {
	case C.AVAuthorizationStatusAuthorized:
		return "authorized"
	case C.AVAuthorizationStatusDenied:
		return "denied"
	case C.AVAuthorizationStatusRestricted:
		return "restricted"
	default:
		return "notDetermined"
	}
}

// RequestMicrophoneAccess shows the macOS microphone prompt if the user has not
// answered it yet and blocks until they do; otherwise it returns at once. Call
// it off the main thread. The process must have NSMicrophoneUsageDescription in
// its Info.plist or macOS kills it.
func RequestMicrophoneAccess() bool {
	switch MicrophoneStatus() {
	case "authorized":
		return true
	case "notDetermined":
		return bool(C.requestMic())
	default:
		return false
	}
}

func privacySettingsURL(pane string) (string, error) {
	switch pane {
	case "accessibility":
		return "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility", nil
	case "microphone":
		return "x-apple.systempreferences:com.apple.preference.security?Privacy_Microphone", nil
	default:
		return "", fmt.Errorf("unknown privacy pane %q", pane)
	}
}

func tccService(pane string) (string, error) {
	switch pane {
	case "accessibility":
		return "Accessibility", nil
	case "microphone":
		return "Microphone", nil
	default:
		return "", fmt.Errorf("unknown privacy pane %q", pane)
	}
}

// OpenPrivacySettings opens System Settings › Privacy & Security at pane:
// "accessibility" or "microphone".
func OpenPrivacySettings(pane string) error {
	url, err := privacySettingsURL(pane)
	if err != nil {
		return err
	}
	return exec.Command("open", url).Run()
}

// ResetPermission clears a stale macOS TCC grant for VoxFlow's bundle ID so
// the user can re-grant it cleanly after an ad-hoc or certificate-change update.
func ResetPermission(pane string) error {
	service, err := tccService(pane)
	if err != nil {
		return err
	}
	out, err := exec.Command("/usr/bin/tccutil", "reset", service, "com.wails.voxflow").CombinedOutput()
	if err != nil {
		return fmt.Errorf("reset %s permission: %w (%s)", service, err, string(out))
	}
	return nil
}
