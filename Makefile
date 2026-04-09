APPS := Stack Focus
APP ?=

ifeq ($(strip $(APP)),)
SELECTED_APPS := $(APPS)
else
SELECTED_APPS := $(strip $(shell \
	for app in $(APPS); do \
		if [ "$$(printf '%s' "$(APP)" | tr '[:upper:]' '[:lower:]')" = "$$(printf '%s' "$$app" | tr '[:upper:]' '[:lower:]')" ]; then \
			echo $$app; \
			break; \
		fi; \
	done))
ifeq ($(SELECTED_APPS),)
$(error Unknown APP '$(APP)'. Use one of: $(APPS))
endif
endif

.DEFAULT_GOAL := install

.PHONY: help apps build install

help:
	@echo "Usage:" \
	&& echo "  make <build|install>" \
	&& echo "  make APP=<Stack|Focus> <build|install>" \
	&& echo "" \
	&& echo "Examples:" \
	&& echo "  make build" \
	&& echo "  make APP=Stack install" \
	&& echo "  make APP=focus build"

apps:
	@printf '%s\n' $(APPS)

build install:
	@set -eu; \
	for app in $(SELECTED_APPS); do \
		case "$$app" in \
			Stack) \
				app_name="Stack"; \
				bundle_id="com.erazemk.Stack"; \
				localization_dir="$$app/src/Sources/Stack/en.lproj"; \
				;; \
			Focus) \
				app_name="Focus"; \
				bundle_id="com.erazemk.Focus"; \
				localization_dir=""; \
				;; \
			esac; \
		package_dir="$$app/src"; \
		build_dir="$$app/.build"; \
		app_bundle="$$app_name.app"; \
		app_dir="$$build_dir/$$app_bundle"; \
		install_dir="$$HOME/Applications"; \
		installed_app="$$install_dir/$$app_bundle"; \
		bundle_dir="$$package_dir/Bundle"; \
		echo "==> $$app_name: build"; \
		swift build --package-path "$$package_dir" --scratch-path "$$build_dir" -c release; \
		mkdir -p "$$app_dir/Contents/MacOS" "$$app_dir/Contents/Resources"; \
		if [ -n "$$localization_dir" ]; then \
			mkdir -p "$$app_dir/Contents/Resources/en.lproj"; \
		fi; \
		cp "$$build_dir/release/$$app_name" "$$app_dir/Contents/MacOS/$$app_name"; \
		cp "$$bundle_dir/Info.plist" "$$app_dir/Contents/Info.plist"; \
		cp "$$bundle_dir/Resources/AppIcon.icns" "$$app_dir/Contents/Resources/AppIcon.icns"; \
		if [ -n "$$localization_dir" ]; then \
			cp "$$localization_dir/Localizable.strings" "$$app_dir/Contents/Resources/en.lproj/Localizable.strings"; \
		fi; \
		if [ "$@" = "install" ]; then \
			was_running=0; \
			if pgrep -x "$$app_name" >/dev/null; then \
				was_running=1; \
				echo "Stopping $$app_name..."; \
				osascript -e 'tell application id "'"$$bundle_id"'" to quit' >/dev/null 2>&1 || true; \
				for _ in $$(seq 1 50); do \
					pgrep -x "$$app_name" >/dev/null || break; \
					sleep 0.1; \
				done; \
				if pgrep -x "$$app_name" >/dev/null; then \
					killall "$$app_name" >/dev/null 2>&1 || true; \
					while pgrep -x "$$app_name" >/dev/null; do sleep 0.1; done; \
				fi; \
			fi; \
			mkdir -p "$$install_dir"; \
			if [ -d "$$installed_app" ]; then \
				echo "Replacing $$installed_app..."; \
				rm -rf "$$installed_app"; \
			fi; \
			echo "Installing $$app_bundle to $$install_dir..."; \
			ditto "$$app_dir" "$$installed_app"; \
			if [ "$$was_running" -eq 1 ]; then \
				echo "Restarting $$app_name..."; \
				open "$$installed_app"; \
			else \
				echo "Installed $$app_name to $$installed_app"; \
			fi; \
		fi; \
	done
