# Keep build dependencies project-local and shallow for reproducible local builds.
DEPS_DIR := $(CURDIR)/.dependencies
WHISPER_CPP_DIR := $(DEPS_DIR)/whisper.cpp
WHISPER_CPP_COMMIT := df7638d8229a243af8a4b5a8ae557e0d74e0a0ae
FRAMEWORK_PATH := $(WHISPER_CPP_DIR)/build-apple/whisper.xcframework
LLAMA_CPP_DIR := $(DEPS_DIR)/llama.cpp
LLAMA_CPP_COMMIT := ebc10770ac5a9331824c53ef0c6adad780904dc3
LLAMA_BUILD_DIR := $(LLAMA_CPP_DIR)/build-sottovoice
LLAMA_SERVER_PATH := $(LLAMA_BUILD_DIR)/bin/llama-server
LOCAL_DERIVED_DATA := $(CURDIR)/.local-build

.PHONY: all clean whisper llama setup setup-local-llm build local check healthcheck help dev run

# Default target
all: check build

# Development workflow
dev: build run

# Prerequisites
check:
	@echo "Checking prerequisites..."
	@command -v git >/dev/null 2>&1 || { echo "git is not installed"; exit 1; }
	@command -v xcodebuild >/dev/null 2>&1 || { echo "xcodebuild is not installed (need Xcode)"; exit 1; }
	@command -v swift >/dev/null 2>&1 || { echo "swift is not installed"; exit 1; }
	@echo "Prerequisites OK"

healthcheck: check

# Build process
whisper:
	@mkdir -p $(DEPS_DIR)
	@if [ ! -d "$(FRAMEWORK_PATH)" ]; then \
		echo "Building whisper.xcframework in $(DEPS_DIR)..."; \
		if [ ! -d "$(WHISPER_CPP_DIR)" ]; then \
			git clone --depth 1 https://github.com/ggerganov/whisper.cpp.git $(WHISPER_CPP_DIR); \
		fi; \
		cd $(WHISPER_CPP_DIR) && git fetch --depth 1 origin $(WHISPER_CPP_COMMIT) && git checkout --detach $(WHISPER_CPP_COMMIT); \
		cd $(WHISPER_CPP_DIR) && ./build-xcframework.sh; \
	else \
		echo "whisper.xcframework already built in $(DEPS_DIR), skipping build"; \
	fi

llama:
	@mkdir -p $(DEPS_DIR)
	@if [ ! -x "$(LLAMA_SERVER_PATH)" ]; then \
		echo "Building the embedded llama.cpp runtime..."; \
		if [ ! -d "$(LLAMA_CPP_DIR)" ]; then \
			git clone --depth 1 https://github.com/ggml-org/llama.cpp.git $(LLAMA_CPP_DIR); \
		fi; \
		cd $(LLAMA_CPP_DIR) && git fetch --depth 1 origin $(LLAMA_CPP_COMMIT) && git checkout --detach $(LLAMA_CPP_COMMIT); \
		cmake -S $(LLAMA_CPP_DIR) -B $(LLAMA_BUILD_DIR) \
			-DCMAKE_BUILD_TYPE=Release \
			-DBUILD_SHARED_LIBS=OFF \
			-DGGML_METAL=ON \
			-DGGML_METAL_EMBED_LIBRARY=ON \
			-DGGML_BLAS=ON \
			-DGGML_BLAS_VENDOR=Apple \
			-DLLAMA_BUILD_TESTS=OFF \
			-DLLAMA_BUILD_EXAMPLES=OFF \
			-DLLAMA_BUILD_TOOLS=ON \
			-DLLAMA_BUILD_SERVER=ON \
			-DLLAMA_BUILD_UI=OFF \
			-DLLAMA_CURL=OFF \
			-DLLAMA_OPENSSL=OFF; \
		cmake --build $(LLAMA_BUILD_DIR) --target llama-server --config Release -j 8; \
	else \
		echo "Embedded llama.cpp runtime is ready, skipping build"; \
	fi

setup: whisper llama
	@echo "Whisper framework is ready at $(FRAMEWORK_PATH)"
	@echo "Local model runtime is ready at $(LLAMA_SERVER_PATH)"
	@./script/install_local_model.sh

setup-local-llm: setup
	@echo "Local cleanup dependencies are ready"

build: setup
	xcodebuild -project SottoVoice.xcodeproj -scheme SottoVoice -configuration Debug build

# Build for local use without Apple Developer certificate
local: check setup
	@echo "Building SottoVoice for local use (no Apple Developer certificate required)..."
	@rm -rf "$(LOCAL_DERIVED_DATA)"
	xcodebuild -project SottoVoice.xcodeproj -scheme SottoVoice -configuration Debug \
		-derivedDataPath "$(LOCAL_DERIVED_DATA)" \
		-xcconfig LocalBuild.xcconfig \
		CODE_SIGNING_REQUIRED=NO \
		CODE_SIGNING_ALLOWED=YES \
		DEVELOPMENT_TEAM="" \
		CODE_SIGN_ENTITLEMENTS="$(CURDIR)/VoiceInk/VoiceInk.local.entitlements" \
		SWIFT_ACTIVE_COMPILATION_CONDITIONS='$$(inherited) LOCAL_BUILD' \
		build
	@APP_PATH="$(LOCAL_DERIVED_DATA)/Build/Products/Debug/SottoVoice.app" && \
	if [ -d "$$APP_PATH" ]; then \
		echo "Copying SottoVoice.app to ~/Downloads..."; \
		rm -rf "$$HOME/Downloads/SottoVoice.app"; \
		ditto "$$APP_PATH" "$$HOME/Downloads/SottoVoice.app"; \
		xattr -cr "$$HOME/Downloads/SottoVoice.app"; \
		echo ""; \
		echo "Build complete! App saved to: ~/Downloads/SottoVoice.app"; \
		echo "Run with: open ~/Downloads/SottoVoice.app"; \
		echo ""; \
		echo "Limitations of local builds:"; \
		echo "  - No iCloud dictionary sync"; \
		echo "  - No automatic updates (pull new code and rebuild to update)"; \
	else \
		echo "Error: Could not find built SottoVoice.app at $$APP_PATH"; \
		exit 1; \
	fi

# Run application
run:
	@if [ -d "$$HOME/Downloads/SottoVoice.app" ]; then \
		echo "Opening ~/Downloads/SottoVoice.app..."; \
		open "$$HOME/Downloads/SottoVoice.app"; \
	else \
		echo "Looking for SottoVoice.app in DerivedData..."; \
		APP_PATH=$$(find "$$HOME/Library/Developer/Xcode/DerivedData" -name "SottoVoice.app" -type d | head -1) && \
		if [ -n "$$APP_PATH" ]; then \
			echo "Found app at: $$APP_PATH"; \
			open "$$APP_PATH"; \
		else \
			echo "SottoVoice.app not found. Please run 'make build' or 'make local' first."; \
			exit 1; \
		fi; \
	fi

# Cleanup
clean:
	@echo "Cleaning build artifacts..."
	@rm -rf $(DEPS_DIR)
	@echo "Clean complete"

# Help
help:
	@echo "Available targets:"
	@echo "  check/healthcheck  Check if required CLI tools are installed"
	@echo "  whisper            Clone and build whisper.cpp XCFramework"
	@echo "  llama              Clone and build the embedded llama.cpp runtime"
	@echo "  setup              Prepare local Whisper, llama.cpp, and Qwen"
	@echo "  setup-local-llm    Alias for setup"
	@echo "  build              Build the SottoVoice Xcode project"
	@echo "  local              Build for local use (no Apple Developer certificate needed)"
	@echo "  run                Launch the built SottoVoice app"
	@echo "  dev                Build and run the app (for development)"
	@echo "  all                Run full build process (default)"
	@echo "  clean              Remove build artifacts"
	@echo "  help               Show this help message"
