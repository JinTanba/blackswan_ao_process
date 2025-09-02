#!/bin/bash

# Get the directory of this script
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# Color codes for output
RED='\033[0;31m'    # Red color for errors
YELLOW='\033[0;33m'  # Yellow color for warnings or informational messages
GREEN='\033[0;32m'  # Green color for success messages
NC='\033[0m'        # No Color (reset to default)

# Set variables for directories
SOURCE_DIR="$SCRIPT_DIR/../src"
BUILD_DIR="$SCRIPT_DIR/../build"

# Change to the project root directory
PROJECT_ROOT="$SCRIPT_DIR/.."
cd "$PROJECT_ROOT" || exit 1

# Check if source directory exists
if [ ! -d "$SOURCE_DIR" ]; then
    echo -e "${RED}Error: Source directory '$SOURCE_DIR' not found.${NC}"
    exit 1
fi

# Clean previous builds
rm -rf "$BUILD_DIR"

# Create build directories
mkdir -p "$BUILD_DIR"

# Check if there are any .lua files in the src directory
LUA_FILES=$(find "$SOURCE_DIR" -path "$SOURCE_DIR/test" -prune -o -type f -name "*.lua" -print)
if [ -z "$LUA_FILES" ]; then
    echo -e "${RED}Error: No '.lua' files found in '$SOURCE_DIR' excluding '$SOURCE_DIR/test'.${NC}"
    exit 1
fi

# Navigate to the source directory
cd "$SOURCE_DIR" || exit 1

# Function to build a process
build_process() {
    local main_file="$1"
    local output_file="$2"
    local process_name="$3"
    
    echo -e "${YELLOW}Building $process_name...${NC}"
    
    if [ ! -f "$main_file" ]; then
        echo -e "${RED}Error: Main file '$main_file' not found.${NC}"
        return 1
    fi
    
    # Generate the module list excluding main files and test directory
    MODULE_LIST=()
    while IFS= read -r file; do
        # Skip files in the 'test' directory
        if [[ "$file" == ./test/* ]]; then
            continue
        fi
        # Skip main files
        if [[ "$file" == ./main.lua ]] || [[ "$file" == ./*_main.lua ]]; then
            continue
        fi
        # Remove the leading './' if present
        relative_path="${file#./}"
        # Remove the '.lua' extension
        module_path="${relative_path%.lua}"
        # Replace '/' with '.'
        module_name="${module_path//\//.}"
        MODULE_LIST+=("$module_name")
    done < <(find . -type f -name "*.lua")
    
    # Use amalg.lua to combine Lua files
    if ! amalg.lua -s "$main_file" -o "../build/$output_file" "${MODULE_LIST[@]}" ; then
        echo -e "${RED}Error: 'amalg.lua' command failed for $process_name.${NC}"
        return 1
    fi
    
    echo -e "${GREEN}✓ $process_name built successfully.${NC}"
    return 0
}

# Build FlowRegistry Process (main entry point)
if ! build_process "main.lua" "process.lua" "FlowRegistry Process"; then
    exit 1
fi

# Build Run Process
if ! build_process "run_main.lua" "run_process.lua" "Run Process"; then
    exit 1
fi

# Build LLM Adapter
if ! build_process "llm_adapter_main.lua" "llm_adapter.lua" "LLM Adapter"; then
    exit 1
fi

# Build HTTP Adapter
if ! build_process "http_adapter_main.lua" "http_adapter.lua" "HTTP Adapter"; then
    exit 1
fi

echo -e "${GREEN}All processes built successfully.${NC}"
echo -e "Built files:"
ls -la "$BUILD_DIR/"

exit 0