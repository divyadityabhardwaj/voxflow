package main

import (
	"os/exec"
	"voxflow/internal/injection"
	"voxflow/internal/macos"
)

type Permissions struct {
	Microphone    string `json:"microphone"` // "authorized", "denied", "restricted" or "notDetermined"
	Accessibility bool   `json:"accessibility"`
}

func (a *App) GetPermissions() Permissions {
	return Permissions{Microphone: macos.MicrophoneStatus(), Accessibility: injection.IsAccessibilityGranted()}
}

// RequestMicrophoneAccess shows the macOS prompt if it hasn't been answered, and
// blocks until it is. Bound methods run off the main thread, as it requires.
func (a *App) RequestMicrophoneAccess() bool {
	return macos.RequestMicrophoneAccess()
}

// OpenPrivacySettings opens the "microphone" or "accessibility" pane.
func (a *App) OpenPrivacySettings(pane string) error {
	return macos.OpenPrivacySettings(pane)
}

func (a *App) GetOnboardingCompleted() bool {
	return a.config.GetOnboardingCompleted()
}

func (a *App) CompleteOnboarding() error {
	a.config.SetOnboardingCompleted(true)
	// Accessibility was granted during onboarding; the hold key's event tap needs it.
	_ = a.hotkeyManager.SetHoldKey(a.config.GetPushToTalkKey())
	return a.config.Save()
}

func (a *App) IsAccessibilityGranted() bool {
	return injection.IsAccessibilityGranted()
}

// PromptAccessibilityExplanation opens System Settings at the Accessibility pane.
// It used to show its own dialog first, which macOS then followed with a second one.
func (a *App) PromptAccessibilityExplanation() (bool, error) {
	// Still ask the system, since that is what adds VoxFlow to the pane's list.
	injection.PromptAccessibility()
	if err := exec.Command("open", "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility").Run(); err != nil {
		return false, err
	}
	return true, nil
}

// ResetPermission clears a stale macOS TCC entry for VoxFlow ("accessibility"
// or "microphone") and immediately re-triggers the permission prompt / settings pane.
func (a *App) ResetPermission(pane string) error {
	if err := macos.ResetPermission(pane); err != nil {
		return err
	}
	switch pane {
	case "accessibility":
		_, err := a.PromptAccessibilityExplanation()
		return err
	case "microphone":
		a.RequestMicrophoneAccess()
		return nil
	default:
		return macos.OpenPrivacySettings(pane)
	}
}

func (a *App) needsStartupPermissions() bool {
	if macos.MicrophoneStatus() != "authorized" {
		return true
	}
	return a.config.GetRefinementMode() != "copy-only" && !injection.IsAccessibilityGranted()
}
