# Convenience targets for building on the Mac. See docs/building.md.
#   make project     generate WorkloadWidgets.xcodeproj with XcodeGen
#   make build       Debug build signed with your team (Config/Signing.local.xcconfig)
#   make adhoc       Debug build signed ad-hoc, no Apple ID needed (widgets likely get no data)
#   make install     build Release and copy WorkloadMonitor.app to /Applications
#   make test        run the WorkloadKit unit tests
#   make verify      check the built app bundle layout and signatures
#   make doctor      print checks for "widgets show no data"

PROJECT  := WorkloadWidgets.xcodeproj
SCHEME   := WorkloadMonitor
DERIVED  := build/DerivedData
APP_DBG  := $(DERIVED)/Build/Products/Debug/WorkloadMonitor.app
APP_REL  := $(DERIVED)/Build/Products/Release/WorkloadMonitor.app
# A new build number every build: WidgetKit caches the widget list per extension version, so
# without it new widgets (and the icon) don't show up in the gallery after an update.
BUILD_NO := $(shell date +%Y%m%d%H%M)
XCB      := xcodebuild -project $(PROJECT) -scheme $(SCHEME) -destination 'platform=macOS' -derivedDataPath $(DERIVED) CURRENT_PROJECT_VERSION=$(BUILD_NO)

.PHONY: project build adhoc release install test verify doctor clean

project:
	@command -v xcodegen >/dev/null || { echo "XcodeGen missing: brew install xcodegen"; exit 1; }
	@xcode-select -p | grep -q '\.app/' || { echo "xcode-select points to the Command Line Tools; run: sudo xcode-select -s /Applications/Xcode.app"; exit 1; }
	xcodegen generate

build: project
	$(XCB) -configuration Debug build

adhoc: project
	$(XCB) -configuration Debug build WM_DEVELOPMENT_TEAM= WM_CODE_SIGN_IDENTITY=- WM_CODE_SIGN_STYLE=Manual

release: project
	$(XCB) -configuration Release build

install: release
	@if pgrep -x WorkloadMonitor >/dev/null; then osascript -e 'quit app "WorkloadMonitor"' || pkill -x WorkloadMonitor; sleep 1; fi
	rm -rf /Applications/WorkloadMonitor.app
	cp -R "$(APP_REL)" /Applications/
	touch /Applications/WorkloadMonitor.app
	scripts/register-widgets.sh
	open /Applications/WorkloadMonitor.app

test:
	cd WorkloadKit && swift test

verify:
	scripts/verify-bundle.sh "$(if $(wildcard $(APP_REL)),$(APP_REL),$(APP_DBG))"

doctor:
	scripts/doctor.sh

clean:
	rm -rf build $(PROJECT)
