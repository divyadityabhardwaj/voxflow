//go:build darwin

package macos

import "testing"

func TestTCCService(t *testing.T) {
	for _, tc := range []struct {
		pane string
		want string
	}{
		{"accessibility", "Accessibility"},
		{"microphone", "Microphone"},
	} {
		got, err := tccService(tc.pane)
		if err != nil || got != tc.want {
			t.Errorf("tccService(%q) = (%q, %v), want (%q, nil)", tc.pane, got, err, tc.want)
		}
	}
	if _, err := tccService("camera"); err == nil {
		t.Errorf("tccService(unknown) succeeded, want error")
	}
}
