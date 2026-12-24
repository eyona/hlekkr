package mobile

import (
	"encoding/json"
	"os"
	"regexp"
	"strings"
	"testing"

	"hlekkr/core/brand"
	"hlekkr/internal/fr"
)

// TestIOSLabels: every problem kind the core reports has a label in the iOS
// app too (ios/App/Localizable.xcstrings), found by name (UI/Text.swift).
func TestIOSLabels(t *testing.T) {
	b, err := os.ReadFile("../ios/App/Localizable.xcstrings")
	if err != nil {
		t.Fatal(err)
	}
	var catalog struct {
		Strings map[string]json.RawMessage `json:"strings"`
	}
	if err := json.Unmarshal(b, &catalog); err != nil {
		t.Fatal(err)
	}
	names := []string{
		"folder_state_idle", "folder_state_scanning", "folder_state_syncing", "folder_state_error",
		"network_unmetered", "network_metered", "network_none",
		"type_sendreceive", "type_sendonly", "type_receiveonly", "type_vault",
		"trust_trusted", "trust_untrusted",
	}
	for kind := range fr.Problem {
		names = append(names, "problem_"+strings.ReplaceAll(kind, "-", "_"))
	}
	for _, name := range names {
		if catalog.Strings[name] == nil {
			t.Errorf("Localizable.xcstrings: no %s", name)
		}
	}
}

// TestIOSNames: Xcode cannot read core/brand, nor the version of a release:
// ios/App.xcconfig repeats them.
func TestIOSNames(t *testing.T) {
	b, err := os.ReadFile("../ios/App.xcconfig")
	if err != nil {
		t.Fatal(err)
	}
	gradle, err := os.ReadFile("../android/app/build.gradle.kts")
	if err != nil {
		t.Fatal(err)
	}
	version := regexp.MustCompile(`(?m)^\s*versionName = "(.+)"$`).FindSubmatch(gradle)
	if version == nil {
		t.Fatal("no versionName in build.gradle.kts")
	}
	for name, want := range map[string]string{
		"BRAND_NAME": brand.Name, "BRAND_DISPLAY_NAME": brand.DisplayName, "MARKETING_VERSION": string(version[1]),
	} {
		if !strings.Contains(string(b), "\n"+name+" = "+want+"\n") {
			t.Errorf("App.xcconfig: %s is not %s", name, want)
		}
	}
}
