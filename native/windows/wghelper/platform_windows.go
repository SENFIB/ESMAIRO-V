//go:build windows

package main

import (
	"fmt"
	"os"
	"sort"
	"strings"

	"golang.org/x/sys/windows/registry"
	"esmairo.local/wghelper/winipcfg"
	"golang.org/x/sys/windows"
)

// listInstalledApps reads the Windows uninstall and App Paths registries. It
// does not invent packages for applications that cannot be identified.
func listInstalledApps() ([]map[string]string, error) {
	appPaths := readAppPaths()
	seen := map[string]bool{}
	var result []map[string]string
	roots := []registry.Key{registry.LOCAL_MACHINE, registry.CURRENT_USER}
	keys := []string{
		`SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall`,
		`SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall`,
	}
	for _, root := range roots {
		for _, path := range keys {
			key, err := registry.OpenKey(root, path, registry.READ)
			if err != nil {
				continue
			}
			names, err := key.ReadSubKeyNames(-1)
			key.Close()
			if err != nil {
				continue
			}
			for _, name := range names {
				sub, err := registry.OpenKey(root, path+`\`+name, registry.READ)
				if err != nil {
					continue
				}
				displayName, _, _ := sub.GetValue("DisplayName")
				if displayName == nil || strings.TrimSpace(fmt.Sprint(displayName)) == "" {
					sub.Close()
					continue
				}
				installLocation, _, _ := sub.GetValue("InstallLocation")
				uninstallString, _, _ := sub.GetValue("UninstallString")
				publisher, _, _ := sub.GetValue("Publisher")
				sub.Close()
				exePath := executableFromUninstall(fmt.Sprint(uninstallString))
				if exePath == "" {
					exePath = appPaths[strings.ToLower(name)]
				}
				if exePath == "" && installLocation != nil {
					exePath = fmt.Sprint(installLocation)
				}
				label := fmt.Sprint(displayName)
				if publisher != nil && fmt.Sprint(publisher) != "" {
					label += " · " + fmt.Sprint(publisher)
				}
				identity := strings.ToLower(label + "|" + exePath)
				if seen[identity] {
					continue
				}
				seen[identity] = true
				result = append(result, map[string]string{
					"name":    label,
					"package": name,
					"path":    exePath,
				})
			}
		}
	}
	sort.Slice(result, func(i, j int) bool { return result[i]["name"] < result[j]["name"] })
	return result, nil
}

func readAppPaths() map[string]string {
	result := map[string]string{}
	for _, root := range []registry.Key{registry.LOCAL_MACHINE, registry.CURRENT_USER} {
		for _, path := range []string{
			`SOFTWARE\Microsoft\Windows\CurrentVersion\App Paths`,
			`SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\App Paths`,
		} {
			key, err := registry.OpenKey(root, path, registry.READ)
			if err != nil {
				continue
			}
			names, err := key.ReadSubKeyNames(-1)
			if err == nil {
				for _, name := range names {
					sub, err := registry.OpenKey(root, path+`\`+name, registry.READ)
					if err != nil {
						continue
					}
					value, _, _ := sub.GetValue("")
					sub.Close()
					if value != nil && strings.TrimSpace(fmt.Sprint(value)) != "" {
						result[strings.ToLower(name)] = strings.TrimSpace(fmt.Sprint(value))
					}
				}
			}
			key.Close()
		}
	}
	return result
}

func executableFromUninstall(value string) string {
	value = strings.TrimSpace(value)
	if value == "" {
		return ""
	}
	if strings.HasPrefix(value, `"`) {
		if end := strings.Index(value[1:], `"`); end >= 0 {
			return value[1 : end+1]
		}
	}
	// Uninstall strings often contain arguments. Only retain a existing path;
	// never turn an arbitrary command into an executable path.
	fields := strings.Fields(value)
	if len(fields) > 0 {
		candidate := strings.Trim(fields[0], `"`)
		if info, err := os.Stat(candidate); err == nil && !info.IsDir() {
			return candidate
		}
	}
	return ""
}

func routeTable() (string, error) {
	var output strings.Builder
	for _, family := range []struct {
		name  string
		value winipcfg.AddressFamily
	}{{"IPv4", windows.AF_INET}, {"IPv6", windows.AF_INET6}} {
		rows, err := winipcfg.GetIPForwardTable2(family.value)
		if err != nil {
			return "", fmt.Errorf("reading %s routes: %w", family.name, err)
		}
		fmt.Fprintf(&output, "%s:\n", family.name)
		for _, row := range rows {
			destination := row.DestinationPrefix.Prefix()
			nextHop := row.NextHop.Addr()
			fmt.Fprintf(&output, "%s via %s interface=%d metric=%d\n",
				destination.String(), nextHop.String(), row.InterfaceIndex, row.Metric)
		}
	}
	return output.String(), nil
}

